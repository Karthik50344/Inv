/// Hard limits for files from outside: they are untrusted input.
abstract final class ImportLimits {
  /// Largest accepted file.
  static const int maxFileBytes = 10 * 1024 * 1024;

  /// Most data rows in one sheet; one import is one transaction, so it stays
  /// small enough to be atomic.
  static const int maxRows = 5000;

  /// Most columns in one sheet.
  static const int maxColumns = 60;

  /// Longest cell text.
  static const int maxCellLength = 2000;

  /// Largest unzipped size of a workbook or package (zip-bomb guard).
  static const int maxUnzippedBytes = 60 * 1024 * 1024;

  /// Most files in a workbook or package.
  static const int maxArchiveEntries = 200;

  /// Most sheets read from one workbook.
  static const int maxSheets = 30;
}

/// Limits of one reading / writing run. [standard] is what the simple
/// master-data import uses; [package] is for complete module packages, which
/// can hold many more rows and long JSON cells.
final class SheetLimits {
  /// Creates a set of limits.
  const SheetLimits({
    required this.maxFileBytes,
    required this.maxRows,
    required this.maxColumns,
    required this.maxCellLength,
    required this.maxUnzippedBytes,
    required this.maxArchiveEntries,
    required this.maxSheets,
  });

  /// The limits of [ImportLimits].
  static const SheetLimits standard = SheetLimits(
    maxFileBytes: ImportLimits.maxFileBytes,
    maxRows: ImportLimits.maxRows,
    maxColumns: ImportLimits.maxColumns,
    maxCellLength: ImportLimits.maxCellLength,
    maxUnzippedBytes: ImportLimits.maxUnzippedBytes,
    maxArchiveEntries: ImportLimits.maxArchiveEntries,
    maxSheets: ImportLimits.maxSheets,
  );

  /// Limits for complete module packages.
  static const SheetLimits package = SheetLimits(
    maxFileBytes: 150 * 1024 * 1024,
    maxRows: 500000,
    maxColumns: 60,
    maxCellLength: 32767,
    maxUnzippedBytes: 600 * 1024 * 1024,
    maxArchiveEntries: 200,
    maxSheets: 40,
  );

  /// Largest accepted file.
  final int maxFileBytes;

  /// Most data rows in one sheet.
  final int maxRows;

  /// Most columns in one sheet.
  final int maxColumns;

  /// Longest cell text.
  final int maxCellLength;

  /// Largest unzipped size.
  final int maxUnzippedBytes;

  /// Most files in an archive.
  final int maxArchiveEntries;

  /// Most sheets read from one workbook.
  final int maxSheets;
}
