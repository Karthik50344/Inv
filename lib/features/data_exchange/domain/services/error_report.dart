import 'dart:convert';
import 'dart:typed_data';

import 'package:inventrix/features/data_exchange/domain/entities/import_models.dart';
import 'package:inventrix/features/data_exchange/domain/entities/tabular_data.dart';
import 'package:inventrix/features/data_exchange/domain/services/csv_codec.dart';

/// The error report of an import as a table / CSV.
abstract final class ErrorReport {
  /// One line per finding.
  static TabularData table(ImportPlan plan) => TabularData(
    name: 'import_errors',
    headers: const [
      'row',
      'field',
      'severity',
      'code',
      'message',
      'suggestion',
    ],
    rows: [
      for (final i in plan.allIssues)
        [
          i.row == 0 ? '' : '${i.row}',
          i.field ?? '',
          i.severity.name,
          i.code,
          i.message,
          i.suggestion ?? '',
        ],
    ],
    numericColumns: const {0},
  );

  /// CSV bytes of the report.
  static Uint8List csv(ImportPlan plan) => CsvCodec.encode(table(plan));

  /// CSV text for storing in the history.
  static String csvText(ImportPlan plan, {int maxChars = 200000}) {
    final text = utf8.decode(csv(plan));
    return text.length > maxChars ? text.substring(0, maxChars) : text;
  }
}
