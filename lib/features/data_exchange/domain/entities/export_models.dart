import 'package:equatable/equatable.dart';

/// File format of an export.
enum ExportFormat {
  /// One CSV file per dataset (a ZIP when several datasets are exported).
  csv,

  /// One Excel workbook, one sheet per dataset.
  xlsx,
}

/// Which records of a dataset are exported by status.
enum RecordStatus {
  /// Active and archived.
  all,

  /// Active only.
  active,

  /// Archived only.
  archived,
}

/// What to export from one dataset.
final class ExportSelection extends Equatable {
  /// Creates a selection.
  const ExportSelection({
    required this.datasetId,
    this.ids,
    this.query = '',
    this.status = RecordStatus.all,
    this.columns,
  });

  /// The dataset.
  final String datasetId;

  /// Exactly these records, or all matching the filters when `null`.
  final Set<String>? ids;

  /// Text filter on the record's visible values.
  final String query;

  /// Status filter.
  final RecordStatus status;

  /// Chosen field keys; `null` exports every field. The id column is always
  /// added so the file can be imported again.
  final Set<String>? columns;

  @override
  List<Object?> get props => [datasetId, ids, query, status, columns];
}

/// A finished export.
final class ExportedFile extends Equatable {
  /// Creates the result.
  const ExportedFile({
    required this.fileName,
    required this.bytes,
    required this.mimeType,
    required this.counts,
  });

  /// Suggested file name.
  final String fileName;

  /// The content.
  final List<int> bytes;

  /// MIME type.
  final String mimeType;

  /// Records exported per dataset id.
  final Map<String, int> counts;

  /// Total records.
  int get totalRecords => counts.values.fold(0, (a, b) => a + b);

  @override
  List<Object?> get props => [fileName, bytes.length, mimeType, counts];
}
