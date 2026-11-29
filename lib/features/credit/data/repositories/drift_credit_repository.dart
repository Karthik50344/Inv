import 'package:drift/drift.dart';
import 'package:inventrix/core/database/app_database.dart';
import 'package:inventrix/core/database/database_failure_mapper.dart';
import 'package:inventrix/core/errors/failure.dart';
import 'package:inventrix/core/result/result.dart';
import 'package:inventrix/features/credit/domain/entities/credit_override.dart';
import 'package:inventrix/features/credit/domain/repositories/credit_repository.dart';
import 'package:inventrix/features/payments/domain/entities/party_type.dart';
import 'package:inventrix/features/settings/domain/repositories/settings_repository.dart';
import 'package:inventrix/shared/domain/value_objects/money.dart';

/// [CreditRepository] with plain SQL on the columns and table added in
/// schema 14 and 16 (created by `kSchemaExtraStatementsV14` and
/// `kCreditUnlimitedColumnsV16`, and not part of the generated table
/// classes).
final class DriftCreditRepository implements CreditRepository {
  /// Creates the repository.
  DriftCreditRepository(this._db, this._settings);

  final AppDatabase _db;
  final SettingsRepository _settings;

  static String _table(PartyType type) =>
      type == PartyType.customer ? 'customers' : 'suppliers';

  @override
  Future<Result<Money?>> limitOf(PartyType type, String partyId) async {
    try {
      final rows = await _db
          .customSelect(
            'SELECT credit_limit_minor, credit_limit_currency '
            'FROM ${_table(type)} WHERE id = ?',
            variables: [Variable<String>(partyId)],
          )
          .get();
      if (rows.isEmpty) {
        return Result.failure(
          NotFoundFailure('${type.label} $partyId was not found.'),
        );
      }
      final minor = rows.single.readNullable<int>('credit_limit_minor');
      if (minor == null) {
        return const Result.success(null);
      }
      final currency = (await _settings.getCurrencyConfig()).valueOrNull;
      if (currency == null) {
        return const Result.failure(
          DatabaseFailure('The currency settings could not be read.'),
        );
      }
      final stored = rows.single.readNullable<String>('credit_limit_currency');
      if (stored != currency.currencyCode) {
        return Result.failure(
          ValidationFailure(
            'The credit limit of this ${type.label.toLowerCase()} was set in '
            '${stored ?? 'another currency'}, not ${currency.currencyCode}. '
            'Set it again.',
          ),
        );
      }
      return Result.success(currency.fromMinor(minor));
    } on Object catch (error, stackTrace) {
      return Result.failure(mapDatabaseError(error, stackTrace));
    }
  }

  @override
  Future<Result<void>> setLimit(
    PartyType type,
    String partyId,
    Money? limit,
  ) async {
    try {
      final changed = await _db.customUpdate(
        'UPDATE ${_table(type)} SET credit_limit_minor = ?, '
        'credit_limit_currency = ?, credit_limit_unlimited = 0 WHERE id = ?',
        variables: [
          Variable<int>(limit?.minorUnits),
          Variable<String>(limit?.currencyCode),
          Variable<String>(partyId),
        ],
        updates: const {},
      );
      if (changed == 0) {
        return Result.failure(
          NotFoundFailure('${type.label} $partyId was not found.'),
        );
      }
      return const Result.success(null);
    } on Object catch (error, stackTrace) {
      return Result.failure(mapDatabaseError(error, stackTrace));
    }
  }

  @override
  Future<Result<bool>> isUnlimited(PartyType type, String partyId) async {
    try {
      final rows = await _db
          .customSelect(
            'SELECT credit_limit_unlimited FROM ${_table(type)} WHERE id = ?',
            variables: [Variable<String>(partyId)],
          )
          .get();
      if (rows.isEmpty) {
        return Result.failure(
          NotFoundFailure('${type.label} $partyId was not found.'),
        );
      }
      return Result.success(
        rows.single.read<int>('credit_limit_unlimited') == 1,
      );
    } on Object catch (error, stackTrace) {
      return Result.failure(mapDatabaseError(error, stackTrace));
    }
  }

  @override
  Future<Result<void>> setUnlimited(PartyType type, String partyId) async {
    try {
      final changed = await _db.customUpdate(
        'UPDATE ${_table(type)} SET credit_limit_minor = NULL, '
        'credit_limit_currency = NULL, credit_limit_unlimited = 1 '
        'WHERE id = ?',
        variables: [Variable<String>(partyId)],
        updates: const {},
      );
      if (changed == 0) {
        return Result.failure(
          NotFoundFailure('${type.label} $partyId was not found.'),
        );
      }
      return const Result.success(null);
    } on Object catch (error, stackTrace) {
      return Result.failure(mapDatabaseError(error, stackTrace));
    }
  }

  @override
  Future<Result<void>> recordOverride(CreditOverrideRecord record) async {
    try {
      await _db.customInsert(
        'INSERT INTO credit_overrides (id, party_type, party_id, '
        'document_type, document_id, currency_code, limit_minor, '
        'balance_minor, increase_minor, projected_minor, reason, created_at) '
        'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
        variables: [
          Variable<String>(record.id),
          Variable<String>(
            record.partyIsCustomer
                ? PartyType.customer.dbName
                : PartyType.supplier.dbName,
          ),
          Variable<String>(record.partyId),
          Variable<String>(record.documentType),
          Variable<String>(record.documentId),
          Variable<String>(record.currencyCode),
          Variable<int>(record.limitMinor),
          Variable<int>(record.balanceMinor),
          Variable<int>(record.increaseMinor),
          Variable<int>(record.projectedMinor),
          Variable<String>(record.reason),
          Variable<int>(record.createdAt.toUtc().millisecondsSinceEpoch),
        ],
      );
      return const Result.success(null);
    } on Object catch (error, stackTrace) {
      return Result.failure(mapDatabaseError(error, stackTrace));
    }
  }

  @override
  Future<Result<List<CreditOverrideRecord>>> overridesOf(
    PartyType type,
    String partyId,
  ) async {
    try {
      final rows = await _db
          .customSelect(
            'SELECT * FROM credit_overrides WHERE party_type = ? '
            'AND party_id = ? ORDER BY created_at DESC, id DESC',
            variables: [
              Variable<String>(type.dbName),
              Variable<String>(partyId),
            ],
          )
          .get();
      return Result.success([
        for (final row in rows)
          CreditOverrideRecord(
            id: row.read<String>('id'),
            partyIsCustomer: row.read<String>('party_type') == 'customer',
            partyId: row.read<String>('party_id'),
            documentType: row.read<String>('document_type'),
            documentId: row.read<String>('document_id'),
            currencyCode: row.read<String>('currency_code'),
            limitMinor: row.read<int>('limit_minor'),
            balanceMinor: row.read<int>('balance_minor'),
            increaseMinor: row.read<int>('increase_minor'),
            projectedMinor: row.read<int>('projected_minor'),
            reason: row.read<String>('reason'),
            createdAt: DateTime.fromMillisecondsSinceEpoch(
              row.read<int>('created_at'),
              isUtc: true,
            ),
          ),
      ]);
    } on Object catch (error, stackTrace) {
      return Result.failure(mapDatabaseError(error, stackTrace));
    }
  }
}
