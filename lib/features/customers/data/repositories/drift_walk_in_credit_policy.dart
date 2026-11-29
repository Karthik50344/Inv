import 'package:drift/drift.dart';
import 'package:inventrix/core/database/app_database.dart';
import 'package:inventrix/core/database/database_failure_mapper.dart';
import 'package:inventrix/core/result/result.dart';
import 'package:inventrix/core/utils/epoch.dart';
import 'package:inventrix/features/customers/domain/repositories/walk_in_credit_policy.dart';

/// Keeps the walk-in credit rule in the `app_settings` table. Missing means
/// "not allowed".
final class DriftWalkInCreditPolicy implements WalkInCreditPolicy {
  /// Creates the policy.
  const DriftWalkInCreditPolicy(this._db);

  final AppDatabase _db;

  static const String _key = 'walk_in_credit_allowed';

  @override
  Future<Result<bool>> isCreditAllowed() => guardDatabase(() async {
    final row = await (_db.select(
      _db.appSettings,
    )..where((t) => t.key.equals(_key))).getSingleOrNull();
    return row?.value == 'true';
  });

  @override
  Future<Result<void>> setCreditAllowed(bool value) => guardDatabase(() async {
    await _db
        .into(_db.appSettings)
        .insertOnConflictUpdate(
          AppSettingsCompanion(
            key: const Value(_key),
            value: Value(value ? 'true' : 'false'),
            updatedAt: Value(toEpochMs(DateTime.now())),
          ),
        );
  });
}
