/// How serious a finding is.
enum IssueSeverity {
  /// Blocks the import.
  error,

  /// Shown, does not block.
  warning,
}

/// One finding, with enough detail to fix the file.
final class ImportIssue {
  /// Creates an issue.
  const ImportIssue({
    required this.severity,
    required this.message,
    this.sheet,
    this.row,
    this.column,
    this.value,
  });

  /// An error.
  const ImportIssue.error(
    String message, {
    String? sheet,
    int? row,
    String? column,
    String? value,
  }) : this(
         severity: IssueSeverity.error,
         message: message,
         sheet: sheet,
         row: row,
         column: column,
         value: value,
       );

  /// A warning.
  const ImportIssue.warning(
    String message, {
    String? sheet,
    int? row,
    String? column,
    String? value,
  }) : this(
         severity: IssueSeverity.warning,
         message: message,
         sheet: sheet,
         row: row,
         column: column,
         value: value,
       );

  /// Severity.
  final IssueSeverity severity;

  /// What is wrong.
  final String message;

  /// Sheet (or CSV file) name.
  final String? sheet;

  /// Spreadsheet row number (the header is row 1).
  final int? row;

  /// Column name.
  final String? column;

  /// The supplied value.
  final String? value;

  /// Whether it blocks the import.
  bool get isError => severity == IssueSeverity.error;
}

/// A sheet as read from a file: header and text cells, nothing interpreted.
final class RawSheet {
  /// Creates a sheet.
  const RawSheet({
    required this.name,
    required this.headers,
    required this.rows,
  });

  /// Sheet name.
  final String name;

  /// Header cells.
  final List<String> headers;

  /// Data rows (spreadsheet row number = index + 2).
  final List<List<String>> rows;
}

/// How an import treats records that already exist (same primary key).
enum ImportMode {
  /// Add records that do not exist; leave existing ones untouched.
  insertNew,

  /// Add new records and update existing ones.
  upsert,
}

/// What an import did to one table.
final class TableOutcome {
  /// Creates an outcome.
  const TableOutcome({
    required this.sheet,
    this.inserted = 0,
    this.updated = 0,
    this.unchanged = 0,
  });

  /// Sheet name.
  final String sheet;

  /// Rows added.
  final int inserted;

  /// Rows updated.
  final int updated;

  /// Existing rows left as they were.
  final int unchanged;
}

/// Counts for one sheet in the preview.
final class SheetPreview {
  /// Creates the counts.
  const SheetPreview({
    required this.sheet,
    required this.table,
    required this.total,
    required this.valid,
    required this.invalid,
    required this.existing,
    required this.toInsert,
    required this.toUpdate,
  });

  /// Sheet name.
  final String sheet;

  /// Table name.
  final String table;

  /// Rows in the sheet.
  final int total;

  /// Rows without errors.
  final int valid;

  /// Rows with at least one error.
  final int invalid;

  /// Valid rows whose primary key already exists.
  final int existing;

  /// Rows that would be added.
  final int toInsert;

  /// Rows that would be updated (upsert mode).
  final int toUpdate;
}

/// Everything the user sees before confirming an import.
final class ImportPreview {
  /// Creates a preview.
  const ImportPreview({
    required this.fileName,
    required this.moduleId,
    required this.moduleLabel,
    required this.schemaVersion,
    required this.sheets,
    required this.issues,
    required this.importOrder,
  });

  /// The file.
  final String fileName;

  /// Detected module id (`products`).
  final String moduleId;

  /// Detected module name.
  final String moduleLabel;

  /// Schema version of the file.
  final int schemaVersion;

  /// Counts per sheet, in import order.
  final List<SheetPreview> sheets;

  /// All findings.
  final List<ImportIssue> issues;

  /// Sheets in the order they will be written.
  final List<String> importOrder;

  /// Blocking findings.
  List<ImportIssue> get errors => issues.where((i) => i.isError).toList();

  /// Non-blocking findings.
  List<ImportIssue> get warnings => issues.where((i) => !i.isError).toList();

  /// Whether the import may be confirmed.
  bool get canImport => errors.isEmpty && sheets.isNotEmpty;

  /// Rows in all sheets.
  int get totalRows => sheets.fold(0, (a, s) => a + s.total);

  /// Valid rows in all sheets.
  int get validRows => sheets.fold(0, (a, s) => a + s.valid);

  /// Invalid rows in all sheets.
  int get invalidRows => sheets.fold(0, (a, s) => a + s.invalid);

  /// Rows that already exist.
  int get existingRows => sheets.fold(0, (a, s) => a + s.existing);
}

/// A decoded, validated row ready to be written.
typedef ImportRow = Map<String, Object?>;
