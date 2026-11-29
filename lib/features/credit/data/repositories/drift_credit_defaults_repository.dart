import 'package:drift/drift.dart';
import 'package:inventrix/core/database/app_database.dart';
import 'package:inventrix/core/database/database_failure_mapper.dart';
import 'package:inventrix/core/errors/failure.dart';
import 'package:inventrix/core/result/result.dart';
import 'package:inventrix/core/utils/epoch.dart';
import 'package:inventrix/features/credit/domain/repositories/credit_defaults_repository.dart';
import 'package:inventrix/features/payments/domain/entities/party_type.dart';
import 'package:inventrix/features/settings/domain/repositories/settings_repository.dart';
import 'package:inventrix/shared/domain/value_objects/money.dart';

/// Keeps the default limits in `app_settings`, one row per kind, as
/// `<minor units>|<currency code>`. No row means no default.
final class DriftCreditDefaultsRepository implements CreditDefaultsRepository {
  /// Creates the repository.
  const DriftCreditDefaultsRepository(this._db, this._settings);

  final AppDatabase _db;
  final SettingsRepository _settings;

  static String _key(PartyType type) => 'default_credit_limit_${type.dbName}';

  @override
  Future<Result<Money?>> defaultLimit(PartyType type) async {
    try {
      final row = await (_db.select(
        _db.appSettings,
      )..where((t) => t.key.equals(_key(type)))).getSingleOrNull();
      if (row == null) {
        return const Result.success(null);
      }
      final parts = row.value.split('|');
      final minor = parts.length == 2 ? int.tryParse(parts[0]) : null;
      if (minor == null || minor < 0) {
        return const Result.failure(
          DatabaseFailure('The default credit limit could not be read.'),
        );
      }
      final currency = (await _settings.getCurrencyConfig()).valueOrNull;
      if (currency == null) {
        return const Result.failure(
          DatabaseFailure('The currency settings could not be read.'),
        );
      }
      if (parts[1] != currency.currencyCode) {
        return Result.failure(
          ValidationFailure(
            'The default credit limit for ${type.label.toLowerCase()}s was '
            'set in ${parts[1]}, not ${currency.currencyCode}. Set it again.',
          ),
        );
      }
      return Result.success(currency.fromMinor(minor));
    } on Object catch (error, stackTrace) {
      return Result.failure(mapDatabaseError(error, stackTrace));
    }
  }

  @override
  Future<Result<void>> setDefaultLimit(PartyType type, Money? limit) async {
    try {
      if (limit == null) {
        await (_db.delete(
          _db.appSettings,
        )..where((t) => t.key.equals(_key(type)))).go();
      } else {
        await _db
            .into(_db.appSettings)
            .insertOnConflictUpdate(
              AppSettingsCompanion(
                key: Value(_key(type)),
                value: Value('${limit.minorUnits}|${limit.currencyCode}'),
                updatedAt: Value(toEpochMs(DateTime.now())),
              ),
            );
      }
      return const Result.success(null);
    } on Object catch (error, stackTrace) {
      return Result.failure(mapDatabaseError(error, stackTrace));
    }
  }
}
