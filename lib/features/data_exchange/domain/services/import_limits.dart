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
