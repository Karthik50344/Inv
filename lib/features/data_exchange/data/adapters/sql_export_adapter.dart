import 'package:drift/drift.dart';
import 'package:inventrix/core/database/app_database.dart';
import 'package:inventrix/core/errors/failure.dart';
import 'package:inventrix/core/result/result.dart';
import 'package:inventrix/features/data_exchange/domain/entities/data_record.dart';
import 'package:inventrix/features/data_exchange/domain/entities/dataset_spec.dart';
import 'package:inventrix/features/data_exchange/domain/entities/import_models.dart';
import 'package:inventrix/features/data_exchange/domain/services/dataset_adapter.dart';
import 'package:inventrix/features/data_exchange/domain/services/date_text.dart';
import 'package:inventrix/features/settings/domain/repositories/settings_repository.dart';

/// How a column of an export-only dataset is written.
enum ExportColumnKind {
  /// Text as stored.
  text,

  /// Money: minor units written with the decimals of the document.
  money,

  /// A calendar date (stored as a UTC day).
  date,

  /// A moment in time (ISO 8601, UTC).
  timestamp,

  /// A quantity stored in thousandths.
  quantity,
}

/// One column of an export-only dataset.
final class ExportColumn {
  /// Creates a column; [key] is also the alias in the SQL.
  const ExportColumn(this.key, this.label, [this.kind = ExportColumnKind.text]);

  /// File key and SQL alias.
  final String key;

  /// Display name.
  final String label;

  /// How the value is written.
  final ExportColumnKind kind;
}

/// A financial record set that can be **exported but never imported**:
/// invoices, returns, payments, expenses and stock movements. They are read
/// with one SELECT over the posted documents (nothing is changed, nothing is
/// stored) and are deliberately not part of any import contract: posting,
/// payments and stock go through their own workflows.
final class SqlExportAdapter implements DatasetAdapter {
  /// Creates the adapter. [sql] must return `id`, every column of [columns]
  /// under its key, and `dp` (decimal places) when money columns exist.
  SqlExportAdapter({
    required AppDatabase db,
    required SettingsRepository settings,
    required String id,
    required String label,
    required String description,
    required String titleField,
    required List<ExportColumn> columns,
    required this.sql,
  }) : _db = db,
       _settings = settings,
       _columns = columns,
       spec = DatasetSpec(
         id: id,
         label: label,
         description: description,
         titleField: titleField,
         exportOnly: true,
         fields: [
           const FieldSpec(
             key: 'id',
             label: 'ID',
             kind: FieldKind.text,
             technical: true,
           ),
           for (final c in columns)
             FieldSpec(
               key: c.key,
               label: c.label,
               kind: switch (c.kind) {
                 ExportColumnKind.money => FieldKind.money,
                 ExportColumnKind.date => FieldKind.date,
                 ExportColumnKind.quantity => FieldKind.decimal,
                 _ => FieldKind.text,
               },
               importable: false,
             ),
         ],
       );

  final AppDatabase _db;
  final SettingsRepository _settings;
  final List<ExportColumn> _columns;

  /// The SELECT.
  final String sql;

  @override
  final DatasetSpec spec;

  @override
  String? get currencyCode => null;

  static String _money(int minor, int dp) {
    final neg = minor < 0;
    final abs = minor.abs();
    if (dp == 0) {
      return '${neg ? '-' : ''}$abs';
    }
    final s = abs.toString().padLeft(dp + 1, '0');
    return '${neg ? '-' : ''}${s.substring(0, s.length - dp)}.${s.substring(s.length - dp)}';
  }

  static String _quantity(int milli) {
    final neg = milli < 0;
    final abs = milli.abs();
    final whole = abs ~/ 1000;
    final frac = (abs % 1000).toString().padLeft(3, '0');
    final trimmed = frac.replaceFirst(RegExp(r'0+$'), '');
    return '${neg ? '-' : ''}$whole${trimmed.isEmpty ? '' : '.$trimmed'}';
  }

  @override
  Future<Result<List<DataRecord>>> records() async {
    try {
      final currency = (await _settings.getCurrencyConfig()).valueOrNull;
      final fallbackDp = currency?.decimalPlaces ?? 2;
      final rows = await _db.customSelect(sql).get();
      final result = <DataRecord>[];
      for (final r in rows) {
        final dp = r.data.containsKey('dp')
            ? (r.read<int?>('dp') ?? fallbackDp)
            : fallbackDp;
        final values = <String, String>{};
        for (final c in _columns) {
          switch (c.kind) {
            case ExportColumnKind.money:
              final v = r.read<int?>(c.key);
              values[c.key] = v == null ? '' : _money(v, dp);
            case ExportColumnKind.quantity:
              final v = r.read<int?>(c.key);
              values[c.key] = v == null ? '' : _quantity(v);
            case ExportColumnKind.date:
              final v = r.read<int?>(c.key);
              values[c.key] = v == null
                  ? ''
                  : DateText.format(
                      DateTime.fromMillisecondsSinceEpoch(v, isUtc: true),
                    );
            case ExportColumnKind.timestamp:
              final v = r.read<int?>(c.key);
              values[c.key] = v == null
                  ? ''
                  : DateTime.fromMillisecondsSinceEpoch(
                      v,
                      isUtc: true,
                    ).toIso8601String();
            case ExportColumnKind.text:
              values[c.key] = r.read<Object?>(c.key)?.toString() ?? '';
          }
        }
        result.add(
          DataRecord(id: r.read<String>('id'), version: '0', values: values),
        );
      }
      return Result.success(result);
    } on Object catch (error, stack) {
      return Result.failure(
        DatabaseFailure(
          'The ${spec.label.toLowerCase()} could not be read.',
          cause: error,
          stackTrace: stack,
        ),
      );
    }
  }

  static const Failure _readOnly = ValidationFailure(
    'This dataset can only be exported.',
  );

  @override
  Future<RowCheck> check(Map<String, String> values, DataRecord? existing) async =>
      const RowCheck(
        issues: [
          RowIssue(
            row: 0,
            code: 'export_only',
            message: 'This dataset can only be exported.',
          ),
        ],
        canonical: {},
      );

  @override
  Map<String, String> uniqueKeys(Map<String, String> values) => const {};

  @override
  String? possibleDuplicate(Map<String, String> values, {String? excludeId}) =>
      null;

  @override
  Future<Result<String>> create(Map<String, String> values) async =>
      const Result.failure(_readOnly);

  @override
  Future<Result<void>> update(String id, Map<String, String> values) async =>
      const Result.failure(_readOnly);
}

/// The transaction datasets (export only), as SQL over the posted tables.
List<SqlExportAdapter> transactionExportAdapters(
  AppDatabase db,
  SettingsRepository settings,
) => [
  SqlExportAdapter(
    db: db,
    settings: settings,
    id: 'sales_invoices',
    label: 'Sales invoices',
    description: 'Sales invoices with totals (export only).',
    titleField: 'number',
    columns: const [
      ExportColumn('number', 'Number'),
      ExportColumn('customer_name', 'Customer'),
      ExportColumn('status', 'Status'),
      ExportColumn('invoice_date', 'Invoice date', ExportColumnKind.date),
      ExportColumn('due_date', 'Due date', ExportColumnKind.date),
      ExportColumn('subtotal', 'Subtotal', ExportColumnKind.money),
      ExportColumn('discount_total', 'Discount', ExportColumnKind.money),
      ExportColumn('net_total', 'Net total', ExportColumnKind.money),
      ExportColumn('tax_total', 'Tax', ExportColumnKind.money),
      ExportColumn('total', 'Total', ExportColumnKind.money),
      ExportColumn('currency', 'Currency'),
      ExportColumn('posted_at', 'Posted at', ExportColumnKind.timestamp),
      ExportColumn('void_reason', 'Void reason'),
    ],
    sql:
        'SELECT id, number, customer_name, status, invoice_date, due_date, '
        'subtotal_minor AS subtotal, discount_total_minor AS discount_total, '
        'net_total_minor AS net_total, tax_total_minor AS tax_total, '
        'total_minor AS total, currency_code AS currency, '
        'decimal_places AS dp, posted_at, void_reason '
        'FROM sales_invoices ORDER BY invoice_date, number',
  ),
  SqlExportAdapter(
    db: db,
    settings: settings,
    id: 'purchase_invoices',
    label: 'Purchase invoices',
    description: 'Purchase invoices with totals (export only).',
    titleField: 'number',
    columns: const [
      ExportColumn('number', 'Number'),
      ExportColumn('supplier_name', 'Supplier'),
      ExportColumn('status', 'Status'),
      ExportColumn('invoice_date', 'Invoice date', ExportColumnKind.date),
      ExportColumn('due_date', 'Due date', ExportColumnKind.date),
      ExportColumn('subtotal', 'Subtotal', ExportColumnKind.money),
      ExportColumn('discount_total', 'Discount', ExportColumnKind.money),
      ExportColumn('net_total', 'Net total', ExportColumnKind.money),
      ExportColumn('tax_total', 'Tax', ExportColumnKind.money),
      ExportColumn('total', 'Total', ExportColumnKind.money),
      ExportColumn('currency', 'Currency'),
      ExportColumn('posted_at', 'Posted at', ExportColumnKind.timestamp),
      ExportColumn('void_reason', 'Void reason'),
    ],
    sql:
        'SELECT id, number, supplier_name, status, invoice_date, due_date, '
        'subtotal_minor AS subtotal, discount_total_minor AS discount_total, '
        'net_total_minor AS net_total, tax_total_minor AS tax_total, '
        'total_minor AS total, currency_code AS currency, '
        'decimal_places AS dp, posted_at, void_reason '
        'FROM purchase_invoices ORDER BY invoice_date, number',
  ),
  SqlExportAdapter(
    db: db,
    settings: settings,
    id: 'sales_returns',
    label: 'Sales returns',
    description: 'Sales returns and refunds (export only).',
    titleField: 'number',
    columns: const [
      ExportColumn('number', 'Number'),
      ExportColumn('invoice_number', 'Invoice'),
      ExportColumn('customer_name', 'Customer'),
      ExportColumn('return_date', 'Return date', ExportColumnKind.date),
      ExportColumn('reason', 'Reason'),
      ExportColumn('net_total', 'Net total', ExportColumnKind.money),
      ExportColumn('tax_total', 'Tax', ExportColumnKind.money),
      ExportColumn('total', 'Total', ExportColumnKind.money),
      ExportColumn('refund_amount', 'Refunded', ExportColumnKind.money),
      ExportColumn('refund_method_name', 'Refund method'),
      ExportColumn('currency', 'Currency'),
    ],
    sql:
        'SELECT id, number, invoice_number, customer_name, return_date, '
        'reason, net_total_minor AS net_total, tax_total_minor AS tax_total, '
        'total_minor AS total, refund_amount_minor AS refund_amount, '
        'refund_method_name, currency_code AS currency, decimal_places AS dp '
        'FROM sales_returns ORDER BY return_date, number',
  ),
  SqlExportAdapter(
    db: db,
    settings: settings,
    id: 'purchase_returns',
    label: 'Purchase returns',
    description: 'Purchase returns and refunds (export only).',
    titleField: 'number',
    columns: const [
      ExportColumn('number', 'Number'),
      ExportColumn('invoice_number', 'Invoice'),
      ExportColumn('supplier_name', 'Supplier'),
      ExportColumn('return_date', 'Return date', ExportColumnKind.date),
      ExportColumn('reason', 'Reason'),
      ExportColumn('net_total', 'Net total', ExportColumnKind.money),
      ExportColumn('tax_total', 'Tax', ExportColumnKind.money),
      ExportColumn('total', 'Total', ExportColumnKind.money),
      ExportColumn('refund_amount', 'Refunded', ExportColumnKind.money),
      ExportColumn('refund_method_name', 'Refund method'),
      ExportColumn('currency', 'Currency'),
    ],
    sql:
        'SELECT id, number, invoice_number, supplier_name, return_date, '
        'reason, net_total_minor AS net_total, tax_total_minor AS tax_total, '
        'total_minor AS total, refund_amount_minor AS refund_amount, '
        'refund_method_name, currency_code AS currency, decimal_places AS dp '
        'FROM purchase_returns ORDER BY return_date, number',
  ),
  SqlExportAdapter(
    db: db,
    settings: settings,
    id: 'payments',
    label: 'Payments and refunds',
    description: 'Money received and paid (export only).',
    titleField: 'number',
    columns: const [
      ExportColumn('number', 'Number'),
      ExportColumn('kind', 'Kind'),
      ExportColumn('party_type', 'Party type'),
      ExportColumn('party_name', 'Party'),
      ExportColumn('method_name', 'Method'),
      ExportColumn('payment_date', 'Date', ExportColumnKind.date),
      ExportColumn('amount', 'Amount', ExportColumnKind.money),
      ExportColumn('currency', 'Currency'),
      ExportColumn('reference', 'Reference'),
      ExportColumn('notes', 'Notes'),
    ],
    sql:
        'SELECT id, number, kind, party_type, party_name, method_name, '
        'payment_date, amount_minor AS amount, currency_code AS currency, '
        'decimal_places AS dp, reference, notes '
        'FROM payments ORDER BY payment_date, number',
  ),
  SqlExportAdapter(
    db: db,
    settings: settings,
    id: 'expenses',
    label: 'Expenses',
    description: 'Expense vouchers (export only).',
    titleField: 'number',
    columns: const [
      ExportColumn('number', 'Number'),
      ExportColumn('status', 'Status'),
      ExportColumn('expense_date', 'Date', ExportColumnKind.date),
      ExportColumn('category_name', 'Category'),
      ExportColumn('description', 'Description'),
      ExportColumn('payee', 'Payee'),
      ExportColumn('method_name', 'Method'),
      ExportColumn('net', 'Net', ExportColumnKind.money),
      ExportColumn('tax', 'Tax', ExportColumnKind.money),
      ExportColumn('total', 'Total', ExportColumnKind.money),
      ExportColumn('currency', 'Currency'),
    ],
    sql:
        'SELECT id, number, status, expense_date, category_name, description, '
        'payee, method_name, net_minor AS net, tax_minor AS tax, '
        'total_minor AS total, currency_code AS currency, '
        'decimal_places AS dp FROM expenses ORDER BY expense_date, number',
  ),
  SqlExportAdapter(
    db: db,
    settings: settings,
    id: 'stock_movements',
    label: 'Stock movements',
    description: 'The stock ledger (export only).',
    titleField: 'sku',
    columns: const [
      ExportColumn('sku', 'SKU'),
      ExportColumn('product_name', 'Product'),
      ExportColumn('movement_type', 'Type'),
      ExportColumn('quantity', 'Quantity change', ExportColumnKind.quantity),
      ExportColumn('total_cost', 'Total cost', ExportColumnKind.money),
      ExportColumn('source_type', 'Source'),
      ExportColumn('reason', 'Reason'),
      ExportColumn('occurred_at', 'When', ExportColumnKind.timestamp),
    ],
    sql:
        'SELECT m.id AS id, p.sku AS sku, p.name AS product_name, '
        'm.movement_type AS movement_type, '
        'm.quantity_delta_milli AS quantity, m.total_cost_minor AS total_cost, '
        'm.source_type AS source_type, m.reason AS reason, '
        'm.occurred_at AS occurred_at '
        'FROM stock_movements m JOIN products p ON p.id = m.product_id '
        'ORDER BY m.occurred_at, m.id',
  ),
];
