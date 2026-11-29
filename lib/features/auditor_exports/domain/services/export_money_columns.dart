import 'package:inventrix/features/auditor_exports/domain/entities/export_money.dart';
import 'package:inventrix/features/auditor_exports/domain/entities/export_table.dart';

/// Turns the stored minor-unit columns of an export table into decimal
/// amounts.
///
/// Money is stored as integers in minor units, in columns whose name ends
/// with `_minor` (`total_minor`, `amount_minor`, ...). Written as they are,
/// 1300.00 would appear as 130000. This converts each such cell to an
/// [ExportMoney] and drops the `_minor` suffix from the header
/// (`total_minor` becomes `total`).
///
/// The decimal places are never assumed to be 2. For every row:
///
/// 1. when the table has both `currency_code` and `decimal_places`
///    columns, the row's own `decimal_places` is used (a document keeps the
///    precision it was created with);
/// 2. otherwise the currently configured precision is used (master data,
///    stock values, summaries).
///
/// Nothing else is touched: quantities (`*_milli`), rates (`*_bp`), ids,
/// text and dates keep their values.
abstract final class ExportMoneyColumns {
  static const String _suffix = '_minor';

  /// Fewest fraction digits a currency can have here.
  static const int minDecimals = 0;

  /// Most fraction digits a currency can have here.
  static const int maxDecimals = 4;

  /// Whether [header] names a stored minor-unit amount.
  static bool isMoneyHeader(String header) =>
      header.length > _suffix.length && header.endsWith(_suffix);

  /// The header of the converted column: the name without `_minor`.
  static String moneyHeader(String header) =>
      header.substring(0, header.length - _suffix.length);

  /// Converts [table]. [fallbackDecimals] is the configured precision used
  /// for rows that carry no precision of their own.
  static ExportTable convert(
    ExportTable table, {
    required int fallbackDecimals,
  }) {
    final moneyColumns = <int>[
      for (var i = 0; i < table.headers.length; i++)
        if (isMoneyHeader(table.headers[i])) i,
    ];
    if (moneyColumns.isEmpty) {
      return table;
    }
    final decimalsColumn = table.headers.indexOf('decimal_places');
    final rowScale =
        decimalsColumn >= 0 && table.headers.contains('currency_code');

    // Rename, but never onto a name the table already uses.
    final taken = table.headers.toSet();
    final headers = [...table.headers];
    for (final i in moneyColumns) {
      final renamed = moneyHeader(table.headers[i]);
      if (taken.add(renamed)) {
        headers[i] = renamed;
      }
    }

    final rows = <List<Object?>>[];
    for (final row in table.rows) {
      final scale = rowScale
          ? (_validDecimals(row[decimalsColumn]) ?? fallbackDecimals)
          : fallbackDecimals;
      final converted = [...row];
      for (final i in moneyColumns) {
        final value = row[i];
        if (value is int) {
          converted[i] = ExportMoney(value, scale);
        }
      }
      rows.add(converted);
    }
    return ExportTable(path: table.path, headers: headers, rows: rows);
  }

  static int? _validDecimals(Object? value) =>
      value is int && value >= minDecimals && value <= maxDecimals
      ? value
      : null;
}
