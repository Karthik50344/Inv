import 'dart:convert';
import 'dart:typed_data';

import 'package:inventrix/core/errors/failure.dart';
import 'package:inventrix/core/result/result.dart';
import 'package:inventrix/features/data_exchange/domain/entities/tabular_data.dart';
import 'package:inventrix/features/data_exchange/domain/services/import_limits.dart';

/// CSV reading and writing for the import / export center (RFC 4180, UTF-8).
///
/// Writing guards text cells that start with `=`, `+`, `-`, `@`, tab or
/// carriage return with a leading apostrophe so they cannot run as a
/// spreadsheet formula; reading removes exactly that guard again, so a round
/// trip returns the original text. Numeric columns are not guarded.
abstract final class CsvCodec {
  static const String _guardChars = '=+-@\t\r';

  /// Adds the formula guard to [text] when needed.
  static String guard(String text) =>
      text.isNotEmpty && _guardChars.contains(text[0]) ? "'$text" : text;

  /// Removes the formula guard written by [guard].
  static String unguard(String text) =>
      text.length > 1 && text[0] == "'" && _guardChars.contains(text[1])
      ? text.substring(1)
      : text;

  /// Encodes [table] as CSV bytes (UTF-8 with byte-order mark, so Excel
  /// shows Tamil and other scripts correctly).
  static Uint8List encode(TabularData table) {
    final out = StringBuffer()..write(_line(table.headers.map(_cell)));
    for (final row in table.rows) {
      final cells = <String>[];
      for (var c = 0; c < row.length; c++) {
        final value = row[c];
        cells.add(
          _cell(table.numericColumns.contains(c) ? value : guard(value)),
        );
      }
      out.write(_line(cells));
    }
    return Uint8List.fromList([0xEF, 0xBB, 0xBF, ...utf8.encode('$out')]);
  }

  static String _line(Iterable<String> cells) => '${cells.join(',')}\r\n';

  static String _cell(String text) {
    final needsQuotes =
        text.contains(',') ||
        text.contains('"') ||
        text.contains('\n') ||
        text.contains('\r');
    return needsQuotes ? '"${text.replaceAll('"', '""')}"' : text;
  }

  /// Decodes CSV [bytes] into a table named [name].
  static Result<TabularData> decode(
    Uint8List bytes, {
    required String name,
    SheetLimits limits = SheetLimits.standard,
  }) {
    if (bytes.length > limits.maxFileBytes) {
      return Result.failure(
        ValidationFailure(
          'The file is too large (limit ${limits.maxFileBytes ~/ (1024 * 1024)} MB).',
        ),
      );
    }
    if (bytes.contains(0)) {
      return const Result.failure(
        ValidationFailure('This is not a text (CSV) file.'),
      );
    }
    var start = 0;
    if (bytes.length >= 3 &&
        bytes[0] == 0xEF &&
        bytes[1] == 0xBB &&
        bytes[2] == 0xBF) {
      start = 3;
    }
    final String text;
    try {
      text = utf8.decode(bytes.sublist(start));
    } on FormatException {
      return const Result.failure(
        ValidationFailure(
          'The file is not UTF-8 text. In Excel use "Save as" -> "CSV UTF-8".',
        ),
      );
    }
    final delimiter = _detectDelimiter(text);
    final records = <List<String>>[];
    var row = <String>[];
    final cell = StringBuffer();
    var inQuotes = false;
    var cellStarted = false;
    void endCell() {
      row.add(cell.toString());
      cell.clear();
      cellStarted = false;
    }

    void endRow() {
      endCell();
      if (!(row.length == 1 && row.first.isEmpty)) {
        records.add(row);
      }
      row = <String>[];
    }

    for (var i = 0; i < text.length; i++) {
      final ch = text[i];
      if (inQuotes) {
        if (ch == '"') {
          if (i + 1 < text.length && text[i + 1] == '"') {
            cell.write('"');
            i++;
          } else {
            inQuotes = false;
          }
        } else {
          cell.write(ch);
        }
      } else if (ch == '"' && !cellStarted) {
        inQuotes = true;
        cellStarted = true;
      } else if (ch == delimiter) {
        endCell();
      } else if (ch == '\n' || ch == '\r') {
        if (ch == '\r' && i + 1 < text.length && text[i + 1] == '\n') {
          i++;
        }
        endRow();
      } else {
        cell.write(ch);
        cellStarted = true;
      }
      if (cell.length > limits.maxCellLength) {
        return Result.failure(
          ValidationFailure(
            'A cell is longer than ${limits.maxCellLength} characters.',
          ),
        );
      }
      if (records.length > limits.maxRows + 1) {
        return Result.failure(
          ValidationFailure('The file has more than ${limits.maxRows} rows.'),
        );
      }
    }
    if (inQuotes) {
      return const Result.failure(
        ValidationFailure('The file ends inside a quoted cell.'),
      );
    }
    if (cellStarted || cell.isNotEmpty || row.isNotEmpty) {
      endRow();
    }
    return Result.success(_table(name, records));
  }

  static String _detectDelimiter(String text) {
    final end = text.indexOf('\n');
    final first = end < 0 ? text : text.substring(0, end);
    final counts = {
      ',': ','.allMatches(first).length,
      ';': ';'.allMatches(first).length,
      '\t': '\t'.allMatches(first).length,
    };
    var best = ',';
    for (final e in counts.entries) {
      if (e.value > counts[best]!) {
        best = e.key;
      }
    }
    return best;
  }

  /// Builds a table from raw records: the first is the header, short rows
  /// are padded, text guards are removed.
  static TabularData _table(String name, List<List<String>> records) {
    if (records.isEmpty) {
      return TabularData(name: name, headers: const [], rows: const []);
    }
    final headers = records.first.map((h) => h.trim()).toList();
    final rows = <List<String>>[];
    for (final record in records.skip(1)) {
      final cells = [
        for (var c = 0; c < headers.length; c++)
          c < record.length ? unguard(record[c]) : '',
      ];
      rows.add(cells);
    }
    return TabularData(name: name, headers: headers, rows: rows);
  }
}
