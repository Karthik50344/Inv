import 'dart:convert';

import 'package:drift/drift.dart' show Variable;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inventrix/core/database/app_database.dart';
import 'package:inventrix/features/auditor_exports/data/services/drift_export_data_source.dart';
import 'package:inventrix/features/auditor_exports/domain/entities/export_money.dart';
import 'package:inventrix/features/auditor_exports/domain/entities/export_request.dart';
import 'package:inventrix/features/auditor_exports/domain/entities/export_table.dart';
import 'package:inventrix/features/auditor_exports/domain/services/csv_encoder.dart';

import '../core/database/database_test_helpers.dart';

/// Amounts in the auditor export, read from a real in-memory database:
/// `130000` stored minor units must come out as `1300.00`, with the decimal
/// places of each row's currency. (Written without a Flutter SDK: not yet
/// executed.)
void main() {
  late AppDatabase db;

  Future<ExportTable> read(ExportDataset dataset, String file) async {
    final result = await DriftExportDataSource(db).inSnapshot(
      (snapshot) => snapshot.tables(dataset, const ExportPeriod.all()),
    );
    final tables = result.valueOrNull!;
    return tables.firstWhere((t) => t.path.endsWith(file));
  }

  Object? cell(ExportTable table, int row, String header) =>
      table.rows[row][table.headers.indexOf(header)];

  String csvOf(ExportTable table) =>
      utf8.decode(CsvEncoder.encode(table, withBom: false));

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    await db.initialize();
    await insertUnit(db, 'u1');
    await insertProduct(db, 'p1');
    await insertCustomer(db, 's1');
  });
  tearDown(() => db.close());

  test('1300.00 is exported as 1300.00, not 130000', () async {
    await insertSalesInvoice(
      db,
      'i1',
      totalMinor: 130000,
      netMinor: 110170,
      taxMinor: 19830,
    );
    final table = await read(ExportDataset.salesInvoices, 'sales_invoices.csv');
    expect(table.headers, contains('total'));
    expect(table.headers, isNot(contains('total_minor')));
    expect(cell(table, 0, 'total'), const ExportMoney(130000, 2));
    final csv = csvOf(table);
    expect(csv, contains('1300.00'));
    expect(csv, isNot(contains('130000')));
  });

  test('each invoice keeps the decimals of its own currency', () async {
    await insertSalesInvoice(
      db,
      'i1',
      totalMinor: 130000,
      netMinor: 110170,
      taxMinor: 19830,
    );
    await insertSalesInvoice(
      db,
      'i2',
      totalMinor: 1300,
      netMinor: 1100,
      taxMinor: 200,
    );
    await db.customStatement(
      "UPDATE sales_invoices SET currency_code = 'JPY', decimal_places = 0 "
      "WHERE id = 'i2'",
    );
    final table = await read(ExportDataset.salesInvoices, 'sales_invoices.csv');
    final byId = {
      for (var r = 0; r < table.rows.length; r++)
        cell(table, r, 'id'): cell(table, r, 'total').toString(),
    };
    expect(byId['i1'], '1300.00');
    expect(byId['i2'], '1300');
  });

  test('invoice lines use the decimals of their invoice', () async {
    await insertSalesInvoice(db, 'i1');
    await insertSalesInvoice(db, 'i2');
    await db.customStatement(
      "UPDATE sales_invoices SET currency_code = 'JPY', decimal_places = 0 "
      "WHERE id = 'i2'",
    );
    await insertSalesItem(db, 'l1');
    await insertSalesItem(db, 'l2', invoiceId: 'i2');
    final lines = await read(
      ExportDataset.salesInvoices,
      'sales_invoice_items.csv',
    );
    expect(
      lines.headers,
      containsAll(['currency_code', 'decimal_places', 'total']),
    );
    final byInvoice = {
      for (var r = 0; r < lines.rows.length; r++)
        cell(lines, r, 'invoice_id'): cell(lines, r, 'total').toString(),
    };
    expect(byInvoice['i1'], '11.80'); // stored 1180 with 2 decimals
    expect(byInvoice['i2'], '1180'); // stored 1180 with 0 decimals
  });

  test('master data follows the configured decimal places', () async {
    await db.customStatement(
      'UPDATE products SET selling_price_minor = 12550 WHERE id = ?',
      ['p1'],
    );
    Future<String> price(int decimals) async {
      await db.customStatement(
        "UPDATE app_settings SET value = ? WHERE key = 'currency_decimal_places'",
        ['$decimals'],
      );
      final table = await read(ExportDataset.products, 'products.csv');
      return cell(table, 0, 'selling_price').toString();
    }

    expect(await price(2), '125.50');
    expect(await price(0), '12550');
    expect(await price(3), '12.550');
  });

  test('the stored integers are not changed by exporting', () async {
    await insertSalesInvoice(
      db,
      'i1',
      totalMinor: 130000,
      netMinor: 110170,
      taxMinor: 19830,
    );
    await read(ExportDataset.salesInvoices, 'sales_invoices.csv');
    final row = await db
        .customSelect(
          'SELECT total_minor FROM sales_invoices WHERE id = ?',
          variables: [const Variable<String>('i1')],
        )
        .getSingle();
    expect(row.read<int>('total_minor'), 130000);
  });
}
