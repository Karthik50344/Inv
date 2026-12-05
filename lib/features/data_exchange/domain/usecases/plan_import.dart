import 'package:inventrix/core/errors/failure.dart';
import 'package:inventrix/core/result/result.dart';
import 'package:inventrix/features/data_exchange/domain/entities/import_models.dart';
import 'package:inventrix/features/data_exchange/domain/entities/tabular_data.dart';
import 'package:inventrix/features/data_exchange/domain/services/dataset_registry.dart';
import 'package:inventrix/features/data_exchange/domain/services/import_planner.dart';

/// Dry run of an import: reads the existing records, matches and validates
/// every row and returns the plan. Writes nothing.
final class PlanImport {
  /// Creates the use case.
  const PlanImport({
    required DatasetRegistry registry,
    ImportPlanner planner = const ImportPlanner(),
  }) : _registry = registry,
       _planner = planner;

  final DatasetRegistry _registry;
  final ImportPlanner _planner;

  /// Plans [table] for dataset [datasetId].
  Future<Result<ImportPlan>> call({
    required String datasetId,
    required TabularData table,
    required ColumnMapping mapping,
    required ImportMode mode,
  }) async {
    final adapter = _registry.byId(datasetId);
    if (adapter == null) {
      return const Result.failure(ValidationFailure('Unknown dataset.'));
    }
    return _planner.plan(
      adapter: adapter,
      table: table,
      mapping: mapping,
      mode: mode,
    );
  }
}
