import 'package:inventrix/core/result/result.dart';
import 'package:inventrix/features/credit/domain/entities/credit_override.dart';
import 'package:inventrix/features/payments/domain/entities/party_type.dart';
import 'package:inventrix/shared/domain/value_objects/money.dart';

/// Credit limits and the overrides recorded against them.
abstract interface class CreditRepository {
  /// The own limit of one customer or supplier; `null` when it has none
  /// (the default limit may still apply, see `CreditLimitResolver`).
  ///
  /// A limit stored in another currency than the current one fails (never
  /// reads as "no limit"), so a currency change cannot silently remove it.
  Future<Result<Money?>> limitOf(PartyType type, String partyId);

  /// Sets or clears (`null`) the party's own limit; `NotFoundFailure` if the
  /// party does not exist. Either way the party is no longer marked
  /// unlimited: clearing means "follow the default limit".
  Future<Result<void>> setLimit(PartyType type, String partyId, Money? limit);

  /// Whether the party was explicitly set to unlimited (no limit whatever
  /// the default is).
  Future<Result<bool>> isUnlimited(PartyType type, String partyId);

  /// Marks the party unlimited and removes its own limit; `NotFoundFailure`
  /// if the party does not exist.
  Future<Result<void>> setUnlimited(PartyType type, String partyId);

  /// Appends an override.
  Future<Result<void>> recordOverride(CreditOverrideRecord record);

  /// Overrides recorded for one party, newest first.
  Future<Result<List<CreditOverrideRecord>>> overridesOf(
    PartyType type,
    String partyId,
  );
}
