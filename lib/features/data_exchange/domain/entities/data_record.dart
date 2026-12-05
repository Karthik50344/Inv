import 'package:equatable/equatable.dart';

/// One existing record as text, as exported and as compared on import.
final class DataRecord extends Equatable {
  /// Creates a record.
  const DataRecord({
    required this.id,
    required this.values,
    required this.version,
    this.archived = false,
  });

  /// Internal id; never changed by an import.
  final String id;

  /// Canonical text of every field of the dataset, by field key.
  final Map<String, String> values;

  /// Changes whenever the record changes (its update time). An import
  /// refuses to update a record whose version changed after the preview.
  final String version;

  /// Whether the record is archived (inactive).
  final bool archived;

  @override
  List<Object?> get props => [id, values, version, archived];
}
