import 'package:inventrix/core/result/result.dart';
import 'package:inventrix/features/credit/domain/entities/credit_check.dart';
import 'package:inventrix/features/credit/domain/entities/credit_override.dart';
import 'package:inventrix/features/credit/domain/repositories/credit_defaults_repository.dart';
import 'package:inventrix/features/credit/domain/repositories/credit_repository.dart';
import 'package:inventrix/features/credit/domain/services/credit_limit_guard.dart';
import 'package:inventrix/features/payments/domain/entities/party_type.dart';
import 'package:inventrix/shared/domain/value_objects/money.dart';

/// Guard for tests that are not about credit limits: nobody has a limit.
class AllowAllCreditGuard implements CreditLimitGuard {
  const AllowAllCreditGuard();

  CreditCheck _check(PartyType type, String partyId, Money increase) =>
      CreditCheck(
        partyType: type,
        partyId: partyId,
        partyName: partyId,
        limit: null,
        balance: increase - increase,
        increase: increase,
        status: CreditStatus.noLimit,
      );

  @override
  Future<Result<CreditCheck>> preview({
    required PartyType type,
    required String partyId,
    required Money increase,
  }) async => Result.success(_check(type, partyId, increase));

  @override
  Future<CreditCheck> enforce({
    required PartyType type,
    required String partyId,
    required Money increase,
    required String documentType,
    required String documentId,
    CreditOverrideRequest? override,
  }) async => _check(type, partyId, increase);
}

/// In-memory credit limits and overrides for tests with fake repositories.
class FakeCreditRepository implements CreditRepository {
  final Map<String, Money?> limits = {};
  final Set<String> unlimited = {};
  final List<CreditOverrideRecord> overrides = [];

  String _key(PartyType type, String id) => '${type.dbName}:$id';

  @override
  Future<Result<Money?>> limitOf(PartyType type, String partyId) async =>
      Result.success(limits[_key(type, partyId)]);

  @override
  Future<Result<void>> setLimit(
    PartyType type,
    String partyId,
    Money? limit,
  ) async {
    limits[_key(type, partyId)] = limit;
    unlimited.remove(_key(type, partyId));
    return const Result.success(null);
  }

  @override
  Future<Result<bool>> isUnlimited(PartyType type, String partyId) async =>
      Result.success(unlimited.contains(_key(type, partyId)));

  @override
  Future<Result<void>> setUnlimited(PartyType type, String partyId) async {
    limits[_key(type, partyId)] = null;
    unlimited.add(_key(type, partyId));
    return const Result.success(null);
  }

  @override
  Future<Result<void>> recordOverride(CreditOverrideRecord record) async {
    overrides.add(record);
    return const Result.success(null);
  }

  @override
  Future<Result<List<CreditOverrideRecord>>> overridesOf(
    PartyType type,
    String partyId,
  ) async => Result.success([
    for (final o in overrides.reversed)
      if (o.partyId == partyId &&
          o.partyIsCustomer == (type == PartyType.customer))
        o,
  ]);
}

/// In-memory default credit limits for tests with fake repositories.
class FakeCreditDefaultsRepository implements CreditDefaultsRepository {
  final Map<PartyType, Money?> defaults = {};

  @override
  Future<Result<Money?>> defaultLimit(PartyType type) async =>
      Result.success(defaults[type]);

  @override
  Future<Result<void>> setDefaultLimit(PartyType type, Money? limit) async {
    defaults[type] = limit;
    return const Result.success(null);
  }
}
