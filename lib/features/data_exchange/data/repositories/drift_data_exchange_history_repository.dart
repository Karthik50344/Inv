import 'package:drift/drift.dart';
import 'package:inventrix/core/database/app_database.dart';
import 'package:inventrix/core/errors/failure.dart';
import 'package:inventrix/core/result/result.dart';
import 'package:inventrix/features/data_exchange/domain/entities/history_entry.dart';
import 'package:inventrix/features/data_exchange/domain/repositories/data_exchange_history_repository.dart';

/// History in the `data_exchange_history` table (created by migration 17).
final class DriftDataExchangeHistoryRepository
    implements DataExchangeHistoryRepository {
  /// Creates the repository.
  const DriftDataExchangeHistoryRepository(this._db);

  final AppDatabase _db;

  @override
  Future<Result<void>> add(HistoryEntry e) async {
    try {
      await _db.customStatement(
        'INSERT INTO data_exchange_history (id, kind, datasets, file_name, '
        'status, started_at, finished_at, mode, format, total_rows, '
        'inserted, updated, skipped, failed, message, report) '
        'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
        [
          e.id,
          e.kind.name,
          e.datasets,
          e.fileName,
          e.status,
          e.startedAt.toUtc().millisecondsSinceEpoch,
          e.finishedAt.toUtc().millisecondsSinceEpoch,
          e.mode,
          e.format,
          e.totalRows,
          e.inserted,
          e.updated,
          e.skipped,
          e.failed,
          e.message,
          e.report,
        ],
      );
      return const Result.success(null);
    } on Object catch (error, stack) {
      return Result.failure(
        DatabaseFailure(
          'The history entry could not be saved.',
          cause: error,
          stackTrace: stack,
        ),
      );
    }
  }

  HistoryEntry _entry(QueryRow r) => HistoryEntry(
    id: r.read<String>('id'),
    kind: r.read<String>('kind') == 'import'
        ? HistoryKind.import
        : HistoryKind.export,
    datasets: r.read<String>('datasets'),
    fileName: r.read<String>('file_name'),
    status: r.read<String>('status'),
    startedAt: DateTime.fromMillisecondsSinceEpoch(
      r.read<int>('started_at'),
      isUtc: true,
    ),
    finishedAt: DateTime.fromMillisecondsSinceEpoch(
      r.read<int>('finished_at'),
      isUtc: true,
    ),
    mode: r.readNullable<String>('mode'),
    format: r.readNullable<String>('format'),
    totalRows: r.read<int>('total_rows'),
    inserted: r.read<int>('inserted'),
    updated: r.read<int>('updated'),
    skipped: r.read<int>('skipped'),
    failed: r.read<int>('failed'),
    message: r.readNullable<String>('message'),
    report: r.readNullable<String>('report'),
  );

  @override
  Future<Result<List<HistoryEntry>>> list(
    HistoryKind kind, {
    int limit = 100,
  }) async {
    try {
      final rows = await _db
          .customSelect(
            'SELECT * FROM data_exchange_history WHERE kind = ? '
            'ORDER BY finished_at DESC, id DESC LIMIT ?',
            variables: [Variable.withString(kind.name), Variable.withInt(limit)],
          )
          .get();
      return Result.success(rows.map(_entry).toList());
    } on Object catch (error, stack) {
      return Result.failure(
        DatabaseFailure(
          'The history could not be read.',
          cause: error,
          stackTrace: stack,
        ),
      );
    }
  }

  @override
  Future<Result<HistoryEntry>> getById(String id) async {
    try {
      final rows = await _db
          .customSelect(
            'SELECT * FROM data_exchange_history WHERE id = ?',
            variables: [Variable.withString(id)],
          )
          .get();
      if (rows.isEmpty) {
        return const Result.failure(NotFoundFailure('History entry not found.'));
      }
      return Result.success(_entry(rows.first));
    } on Object catch (error, stack) {
      return Result.failure(
        DatabaseFailure(
          'The history could not be read.',
          cause: error,
          stackTrace: stack,
        ),
      );
    }
  }
}
