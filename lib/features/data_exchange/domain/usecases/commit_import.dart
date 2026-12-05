import 'package:inventrix/core/errors/failure.dart';
import 'package:inventrix/core/result/result.dart';
import 'package:inventrix/core/services/clock.dart';
import 'package:inventrix/core/services/id_generator.dart';
import 'package:inventrix/core/services/transaction_runner.dart';
import 'package:inventrix/features/data_exchange/domain/entities/history_entry.dart';
import 'package:inventrix/features/data_exchange/domain/entities/import_models.dart';
import 'package:inventrix/features/data_exchange/domain/repositories/data_exchange_history_repository.dart';
import 'package:inventrix/features/data_exchange/domain/services/dataset_registry.dart';
import 'package:inventrix/features/data_exchange/domain/services/error_report.dart';
import 'package:inventrix/shared/domain/audit/audit_entry.dart';
import 'package:inventrix/shared/domain/audit/audit_log_repository.dart';

/// Writes the selected rows of a plan.
///
/// **All or nothing.** The whole import is one database transaction: every
/// selected row is created or updated through the dataset's own create /
/// update use case (same validation, audit and uniqueness rules as the
/// screens), and the history entry and an audit entry are written in the
/// same transaction. If one row fails, nothing at all is kept and the history
/// shows a failed import with the row and the reason.
///
/// Before writing, every record to update is read again: if it changed after
/// the preview (another edit, another import), the import is refused so
/// newer data is never overwritten unseen.
final class CommitImport {
  /// Creates the use case.
  const CommitImport({
    required DatasetRegistry registry,
    required TransactionRunner transactions,
    required DataExchangeHistoryRepository history,
    required AuditLogRepository audit,
    required IdGenerator ids,
    required Clock clock,
  }) : _registry = registry,
       _transactions = transactions,
       _history = history,
       _audit = audit,
       _ids = ids,
       _clock = clock;

  final DatasetRegistry _registry;
  final TransactionRunner _transactions;
  final DataExchangeHistoryRepository _history;
  final AuditLogRepository _audit;
  final IdGenerator _ids;
  final Clock _clock;

  /// Imports the rows of [plan] whose numbers are in [selectedRows].
  Future<Result<ImportOutcome>> call({
    required ImportPlan plan,
    required Set<int> selectedRows,
    required String fileName,
    required String format,
  }) async {
    final adapter = _registry.byId(plan.datasetId);
    if (adapter == null) {
      return const Result.failure(ValidationFailure('Unknown dataset.'));
    }
    final rows = [
      for (final r in plan.rows)
        if (r.committable && selectedRows.contains(r.rowNumber)) r,
    ];
    if (rows.isEmpty) {
      return const Result.failure(
        ValidationFailure('No importable rows are selected.'),
      );
    }
    final started = _clock.now();
    final historyId = _ids.newId();
    final skipped = plan.totalRows - rows.length - plan.invalid;
    HistoryEntry entry({
      required String status,
      required DateTime finished,
      int inserted = 0,
      int updated = 0,
      String? message,
    }) => HistoryEntry(
      id: historyId,
      kind: HistoryKind.import,
      datasets: plan.datasetId,
      fileName: fileName,
      status: status,
      startedAt: started,
      finishedAt: finished,
      mode: plan.mode.name,
      format: format,
      totalRows: plan.totalRows,
      inserted: inserted,
      updated: updated,
      skipped: skipped < 0 ? 0 : skipped,
      failed: plan.invalid,
      message: message,
      report: plan.allIssues.isEmpty ? null : ErrorReport.csvText(plan),
    );

    final result = await _transactions.runResult(() async {
      final current = (await adapter.records()).getOrThrow();
      final byId = {for (final r in current) r.id: r};
      for (final row in rows.where((r) => r.action == RowAction.update)) {
        final now = byId[row.matchedId];
        if (now == null || now.version != row.matchedVersion) {
          throw FailureException(
            ValidationFailure(
              'Row ${row.rowNumber} (${row.title}) was changed or removed '
              'after the preview. Nothing was imported; run the preview '
              'again.',
            ),
          );
        }
      }
      var inserted = 0;
      var updated = 0;
      for (final row in rows) {
        final Result<Object?> written;
        if (row.action == RowAction.create) {
          written = await adapter.create(row.values);
          inserted++;
        } else {
          written = await adapter.update(row.matchedId!, row.values);
          updated++;
        }
        if (written.isFailure) {
          throw FailureException(
            ValidationFailure(
              'Row ${row.rowNumber} (${row.title}): '
              '${written.failureOrNull!.message} Nothing was imported.',
            ),
          );
        }
      }
      final finished = _clock.now();
      (await _history.add(
        entry(
          status: 'completed',
          finished: finished,
          inserted: inserted,
          updated: updated,
        ),
      )).getOrThrow();
      (await _audit.record(
        AuditEntry(
          id: _ids.newId(),
          entityType: 'data_import',
          entityId: historyId,
          action: 'imported',
          summary:
              'Imported ${plan.datasetId} from $fileName: $inserted created, '
              '$updated updated.',
          occurredAt: finished,
          metadata: {
            'dataset': plan.datasetId,
            'mode': plan.mode.name,
            'inserted': inserted,
            'updated': updated,
            'fileName': fileName,
          },
        ),
      )).getOrThrow();
      return ImportOutcome(
        historyId: historyId,
        inserted: inserted,
        updated: updated,
        skipped: skipped < 0 ? 0 : skipped,
        failed: plan.invalid,
      );
    });
    final failure = result.failureOrNull;
    if (failure != null) {
      // Rolled back: record the failed attempt on its own.
      await _history.add(
        entry(
          status: 'failed',
          finished: _clock.now(),
          message: failure.message,
        ),
      );
    }
    return result;
  }
}
