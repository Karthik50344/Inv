import 'package:inventrix/core/result/result.dart';
import 'package:inventrix/features/credit/domain/entities/credit_override.dart';
import 'package:inventrix/features/payments/domain/entities/party_type.dart';
import 'package:inventrix/shared/domain/value_objects/money.dart';

/// Credit limits and the overrides recorded against them.
abstract interface class CreditRepository {
  /// The limit of one customer or supplier; `null` when there is none.
  ///
  /// A limit stored in another currency than the current one fails (never
  /// reads as "no limit"), so a currency change cannot silently remove it.
  Future<Result<Money?>> limitOf(PartyType type, String partyId);

  /// Sets or clears (`null`) the limit; `NotFoundFailure` if the party does
  /// not exist.
  Future<Result<void>> setLimit(PartyType type, String partyId, Money? limit);

  /// Appends an override.
  Future<Result<void>> recordOverride(CreditOverrideRecord record);

  /// Overrides recorded for one party, newest first.
  Future<Result<List<CreditOverrideRecord>>> overridesOf(
    PartyType type,
    String partyId,
  );
}
