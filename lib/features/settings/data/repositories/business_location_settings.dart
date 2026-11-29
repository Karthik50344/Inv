import 'package:drift/drift.dart';
import 'package:inventrix/core/database/app_database.dart';
import 'package:inventrix/core/utils/epoch.dart';

/// City, state and postal code of the business, kept in `app_settings`
/// next to the single business profile row (no schema change).
///
/// The state is what the tax calculation compares with the customer's or
/// supplier's state. An older tax preference (`tax_region_code`, entered
/// before the state was part of the business profile) is shown as the state
/// until the profile is saved, so nothing that already worked stops working.
final class BusinessLocationSettings {
  /// Creates the accessor.
  const BusinessLocationSettings(this._db);

  final AppDatabase _db;

  static const String _city = 'business_city';
  static const String _state = 'business_state';
  static const String _postal = 'business_postal_code';
  static const String _legacyRegion = 'tax_region_code';

  /// Reads the three values; missing values are `null`.
  Future<({String? city, String? state, String? postalCode})> read() async {
    final rows = await _db
        .customSelect(
          'SELECT key, value FROM app_settings WHERE key IN (?, ?, ?, ?)',
          variables: [
            const Variable<String>(_city),
            const Variable<String>(_state),
            const Variable<String>(_postal),
            const Variable<String>(_legacyRegion),
          ],
        )
        .get();
    final values = {
      for (final r in rows) r.read<String>('key'): r.read<String>('value'),
    };
    String? clean(String? v) => (v == null || v.trim().isEmpty) ? null : v;
    return (
      city: clean(values[_city]),
      state: clean(values[_state]) ?? clean(values[_legacyRegion]),
      postalCode: clean(values[_postal]),
    );
  }

  /// Saves the three values; `null` removes one.
  Future<void> write({String? city, String? state, String? postalCode}) async {
    await _put(_city, city);
    await _put(_state, state);
    await _put(_postal, postalCode);
  }

  Future<void> _put(String key, String? value) async {
    if (value == null) {
      await (_db.delete(_db.appSettings)..where((t) => t.key.equals(key))).go();
      return;
    }
    await _db
        .into(_db.appSettings)
        .insertOnConflictUpdate(
          AppSettingsCompanion(
            key: Value(key),
            value: Value(value),
            updatedAt: Value(toEpochMs(DateTime.now())),
          ),
        );
  }
}
