import 'package:inventrix/core/result/result.dart';
import 'package:inventrix/features/pos/domain/entities/pos_settings.dart';

/// Persistence contract for [PosSettings].
abstract interface class PosSettingsRepository {
  /// Loads the settings; anything never saved (or unreadable) has its
  /// default, so an old backup never blocks the till.
  Future<Result<PosSettings>> load();

  /// Reads, changes and saves the settings in one step, so two screens
  /// cannot overwrite each other's change. Returns the saved settings.
  Future<Result<PosSettings>> update(
    PosSettings Function(PosSettings current) change,
  );
}
