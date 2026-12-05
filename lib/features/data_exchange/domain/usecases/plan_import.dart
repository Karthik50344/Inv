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
    int? templateVersion,
  }) async {
    final adapter = _registry.byId(datasetId);
    if (adapter == null) {
      return const Result.failure(ValidationFailure('Unknown dataset.'));
    }
    if (adapter.spec.exportOnly) {
      return const Result.failure(
        ValidationFailure('This dataset can only be exported.'),
      );
    }
    if (templateVersion != null &&
        templateVersion != adapter.spec.schemaVersion) {
      // The file was made from another layout of this dataset: its columns
      // may mean something else, so nothing is read.
      return Result.success(
        ImportPlan(
          datasetId: datasetId,
          mode: mode,
          rows: const [],
          fileIssues: [
            RowIssue(
              row: 0,
              code: 'layout_version',
              message:
                  'This file uses layout version $templateVersion of '
                  '${adapter.spec.label}, but this app expects version '
                  '${adapter.spec.schemaVersion}.',
              suggestion: 'Download a fresh template or export again.',
            ),
          ],
        ),
      );
    }
    return _planner.plan(
      adapter: adapter,
      table: table,
      mapping: mapping,
      mode: mode,
    );
  }
}
