import 'package:equatable/equatable.dart';
import 'package:inventrix/core/result/result.dart';
import 'package:inventrix/features/data_exchange/domain/entities/data_record.dart';
import 'package:inventrix/features/data_exchange/domain/entities/dataset_spec.dart';
import 'package:inventrix/features/data_exchange/domain/entities/import_models.dart';

/// The result of validating one row's final values (nothing is written).
final class RowCheck extends Equatable {
  /// Creates a check result.
  const RowCheck({required this.issues, required this.canonical});

  /// Problems found; `row` is `0`, the planner sets the real row number.
  final List<RowIssue> issues;

  /// The values as they would be stored (canonical text per field key).
  final Map<String, String> canonical;

  /// Whether any issue is an error.
  bool get hasErrors => issues.any((i) => i.severity == IssueSeverity.error);

  @override
  List<Object?> get props => [issues, canonical];
}

/// Everything the generic export and import engine needs to know about one
/// dataset. Implementations reuse the existing domain validators and create /
/// update use cases; nothing here talks to tables directly.
abstract interface class DatasetAdapter {
  /// The file contract.
  DatasetSpec get spec;

  /// The configured currency code (for money columns), known after
  /// [records].
  String? get currencyCode;

  /// All existing records, archived included. Also refreshes the lookup data
  /// (categories, units, ...) used by [check]; call it before planning and
  /// before committing.
  Future<Result<List<DataRecord>>> records();

  /// Validates the final [values] of one row (existing values overlaid with
  /// the imported ones) with the existing validators. [existing] is the
  /// record being updated, `null` for a new record.
  Future<RowCheck> check(Map<String, String> values, DataRecord? existing);

  /// Normalised business keys of [values] (for example `sku` -> `FR001`).
  /// Only keys whose field has a value are returned.
  Map<String, String> uniqueKeys(Map<String, String> values);

  /// For datasets without a unique business key (customers, suppliers): a
  /// description of an existing record that looks like the same party
  /// (same phone, e-mail or tax id), or `null`.
  String? possibleDuplicate(Map<String, String> values, {String? excludeId});

  /// Creates a record through the existing create use case; returns its id.
  Future<Result<String>> create(Map<String, String> values);

  /// Updates record [id] through the existing update use case.
  Future<Result<void>> update(String id, Map<String, String> values);
}
