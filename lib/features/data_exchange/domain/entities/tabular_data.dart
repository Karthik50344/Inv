import 'package:equatable/equatable.dart';

/// A table read from (or to be written to) a CSV file or one sheet of a
/// workbook. Every cell is text; empty cells are empty strings.
final class TabularData extends Equatable {
  /// Creates a table.
  const TabularData({
    required this.name,
    required this.headers,
    required this.rows,
    this.numericColumns = const {},
    this.warnings = const [],
  });

  /// Sheet or file name (without extension).
  final String name;

  /// The header row.
  final List<String> headers;

  /// The data rows; each row has exactly [headers] cells.
  final List<List<String>> rows;

  /// Columns written as numbers (not text) in a workbook. They are also
  /// exempt from the spreadsheet-formula guard, since "-5" is a number.
  final Set<int> numericColumns;

  /// Things worth telling the user about the file (for example that
  /// formulas were ignored).
  final List<String> warnings;

  @override
  List<Object?> get props => [name, headers, rows, numericColumns, warnings];
}
