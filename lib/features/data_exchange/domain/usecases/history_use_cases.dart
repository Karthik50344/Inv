import 'package:inventrix/core/result/result.dart';
import 'package:inventrix/features/data_exchange/domain/entities/history_entry.dart';
import 'package:inventrix/features/data_exchange/domain/repositories/data_exchange_history_repository.dart';

/// Lists the import or export history.
final class ListDataExchangeHistory {
  /// Creates the use case.
  const ListDataExchangeHistory(this._history);

  final DataExchangeHistoryRepository _history;

  /// The newest entries of [kind].
  Future<Result<List<HistoryEntry>>> call(HistoryKind kind, {int limit = 100}) =>
      _history.list(kind, limit: limit);
}

/// Reads one history entry.
final class GetDataExchangeHistoryEntry {
  /// Creates the use case.
  const GetDataExchangeHistoryEntry(this._history);

  final DataExchangeHistoryRepository _history;

  /// The entry [id].
  Future<Result<HistoryEntry>> call(String id) => _history.getById(id);
}
