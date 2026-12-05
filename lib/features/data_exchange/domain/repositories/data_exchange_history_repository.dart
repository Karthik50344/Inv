import 'package:inventrix/core/result/result.dart';
import 'package:inventrix/features/data_exchange/domain/entities/history_entry.dart';

/// Keeps the import and export history. The uploaded files themselves are
/// not stored; only the summary and the error report are.
abstract interface class DataExchangeHistoryRepository {
  /// Adds an entry.
  Future<Result<void>> add(HistoryEntry entry);

  /// The newest entries of [kind].
  Future<Result<List<HistoryEntry>>> list(HistoryKind kind, {int limit = 100});

  /// One entry.
  Future<Result<HistoryEntry>> getById(String id);
}
