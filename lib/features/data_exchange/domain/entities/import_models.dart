import 'package:equatable/equatable.dart';

/// What an import may do with the records of the file.
enum ImportMode {
  /// Create records that do not exist; skip the others.
  addOnly,

  /// Update records that exist; skip the others.
  updateOnly,

  /// Create new and update existing records (recommended).
  addAndUpdate,
}

/// What a row will do.
enum RowAction {
  /// A new record.
  create,

  /// Changes an existing record.
  update,

  /// Matches an existing record that already has these values.
  unchanged,

  /// Left out because of the import mode.
  skip,

  /// Cannot be imported (see the issues).
  invalid,
}

/// How serious a finding is.
enum IssueSeverity {
  /// The row cannot be imported.
  error,

  /// The row can be imported; the user should know.
  warning,
}

/// One finding about a row or the file.
final class RowIssue extends Equatable {
  /// Creates an issue.
  const RowIssue({
    required this.row,
    required this.code,
    required this.message,
    this.field,
    this.severity = IssueSeverity.error,
    this.suggestion,
  });

  /// Row number in the file (1 = header, first data row = 2); `0` for the
  /// file itself.
  final int row;

  /// Field key, if the issue belongs to one column.
  final String? field;

  /// Stable machine code (`required`, `unknown_category`, ...).
  final String code;

  /// Explanation for the user.
  final String message;

  /// Error or warning.
  final IssueSeverity severity;

  /// What to do about it.
  final String? suggestion;

  @override
  List<Object?> get props => [row, field, code, message, severity, suggestion];
}

/// A changed field of an update.
final class FieldChange extends Equatable {
  /// Creates a change.
  const FieldChange({
    required this.field,
    required this.label,
    required this.before,
    required this.after,
  });

  /// Field key.
  final String field;

  /// Field label.
  final String label;

  /// Existing value.
  final String before;

  /// Imported value.
  final String after;

  @override
  List<Object?> get props => [field, label, before, after];
}

/// Which file column feeds which field.
final class ColumnMapping extends Equatable {
  /// Creates a mapping: field key -> column index in the file.
  const ColumnMapping(this.columns);

  /// Field key -> index of the source column.
  final Map<String, int> columns;

  /// Whether [field] is fed by a column.
  bool has(String field) => columns.containsKey(field);

  /// Copy with [field] mapped to [index] (`null` removes it).
  ColumnMapping with_(String field, int? index) {
    final next = Map<String, int>.of(columns);
    if (index == null) {
      next.remove(field);
    } else {
      next[field] = index;
    }
    return ColumnMapping(next);
  }

  @override
  List<Object?> get props => [columns];
}

/// The outcome of checking one row.
final class PlannedRow extends Equatable {
  /// Creates a planned row.
  const PlannedRow({
    required this.rowNumber,
    required this.title,
    required this.action,
    this.issues = const [],
    this.changes = const [],
    this.matchedId,
    this.matchedVersion,
    this.values = const {},
  });

  /// Row number in the file.
  final int rowNumber;

  /// Primary identifier shown in lists (name or SKU).
  final String title;

  /// What the row will do.
  final RowAction action;

  /// Findings, errors and warnings.
  final List<RowIssue> issues;

  /// Before / after of an update (only the fields that change).
  final List<FieldChange> changes;

  /// Existing record id (update / unchanged).
  final String? matchedId;

  /// Version of the existing record when it was read.
  final String? matchedVersion;

  /// The final values that will be written (canonical text by field key).
  final Map<String, String> values;

  /// Whether this row can be committed.
  bool get committable =>
      action == RowAction.create || action == RowAction.update;

  /// Error issues of this row.
  Iterable<RowIssue> get errors =>
      issues.where((i) => i.severity == IssueSeverity.error);

  @override
  List<Object?> get props => [
    rowNumber,
    title,
    action,
    issues,
    changes,
    matchedId,
    matchedVersion,
    values,
  ];
}

/// The dry-run result of an import: nothing has been written.
final class ImportPlan extends Equatable {
  /// Creates a plan.
  const ImportPlan({
    required this.datasetId,
    required this.mode,
    required this.rows,
    this.fileIssues = const [],
  });

  /// The dataset.
  final String datasetId;

  /// The chosen mode.
  final ImportMode mode;

  /// Every data row of the file.
  final List<PlannedRow> rows;

  /// Findings about the file or the mapping as a whole.
  final List<RowIssue> fileIssues;

  int _count(RowAction a) => rows.where((r) => r.action == a).length;

  /// Rows in the file.
  int get totalRows => rows.length;

  /// Rows that will create records.
  int get creates => _count(RowAction.create);

  /// Rows that will change records.
  int get updates => _count(RowAction.update);

  /// Rows that match a record already holding the same values.
  int get unchanged => _count(RowAction.unchanged);

  /// Rows left out by the mode.
  int get skipped => _count(RowAction.skip);

  /// Rows that cannot be imported.
  int get invalid => _count(RowAction.invalid);

  /// Rows that can be imported (create or update).
  int get valid => creates + updates;

  /// Every issue of the file and its rows.
  List<RowIssue> get allIssues => [
    ...fileIssues,
    for (final row in rows) ...row.issues,
  ];

  /// The row with [rowNumber], or `null`.
  PlannedRow? row(int rowNumber) {
    for (final r in rows) {
      if (r.rowNumber == rowNumber) {
        return r;
      }
    }
    return null;
  }

  @override
  List<Object?> get props => [datasetId, mode, rows, fileIssues];
}

/// What was done.
final class ImportOutcome extends Equatable {
  /// Creates an outcome.
  const ImportOutcome({
    required this.historyId,
    required this.inserted,
    required this.updated,
    required this.skipped,
    required this.failed,
  });

  /// The history entry of this import.
  final String historyId;

  /// Records created.
  final int inserted;

  /// Records changed.
  final int updated;

  /// Rows not imported on purpose (mode, unchanged, not selected).
  final int skipped;

  /// Rows that were invalid.
  final int failed;

  @override
  List<Object?> get props => [historyId, inserted, updated, skipped, failed];
}
