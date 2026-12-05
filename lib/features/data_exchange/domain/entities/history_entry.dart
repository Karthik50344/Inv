import 'package:equatable/equatable.dart';

/// Import or export.
enum HistoryKind {
  /// A file brought into the app.
  import,

  /// A file written out of the app.
  export,
}

/// One import or export in the history.
final class HistoryEntry extends Equatable {
  /// Creates an entry.
  const HistoryEntry({
    required this.id,
    required this.kind,
    required this.datasets,
    required this.fileName,
    required this.status,
    required this.startedAt,
    required this.finishedAt,
    this.mode,
    this.format,
    this.totalRows = 0,
    this.inserted = 0,
    this.updated = 0,
    this.skipped = 0,
    this.failed = 0,
    this.message,
    this.report,
  });

  /// Unique id (also the import id in the audit trail).
  final String id;

  /// Import or export.
  final HistoryKind kind;

  /// Dataset ids, comma separated.
  final String datasets;

  /// The file name.
  final String fileName;

  /// `completed`, `failed`.
  final String status;

  /// Start time.
  final DateTime startedAt;

  /// End time.
  final DateTime finishedAt;

  /// Import mode name (imports).
  final String? mode;

  /// File format (`csv`, `xlsx`).
  final String? format;

  /// Rows in the file (imports) or records written (exports).
  final int totalRows;

  /// Records created.
  final int inserted;

  /// Records changed.
  final int updated;

  /// Rows skipped on purpose.
  final int skipped;

  /// Rows that were invalid.
  final int failed;

  /// Why it failed, or a short note.
  final String? message;

  /// The error report as CSV text (imports with findings).
  final String? report;

  /// Whether it finished successfully.
  bool get completed => status == 'completed';

  @override
  List<Object?> get props => [
    id,
    kind,
    datasets,
    fileName,
    status,
    startedAt,
    finishedAt,
    mode,
    format,
    totalRows,
    inserted,
    updated,
    skipped,
    failed,
    message,
    report,
  ];
}
