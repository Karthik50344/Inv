import 'package:inventrix/features/data_exchange/domain/services/dataset_adapter.dart';

/// The datasets that have a safe export / import contract.
final class DatasetRegistry {
  /// Creates the registry; [adapters] are listed in dependency order
  /// (categories and units before products).
  DatasetRegistry(List<DatasetAdapter> adapters)
    : adapters = List.unmodifiable(adapters),
      _byId = {for (final a in adapters) a.spec.id: a};

  /// All adapters, in dependency order.
  final List<DatasetAdapter> adapters;

  final Map<String, DatasetAdapter> _byId;

  /// The adapter of dataset [id], or `null`.
  DatasetAdapter? byId(String id) => _byId[id];
}
