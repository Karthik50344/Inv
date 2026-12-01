import 'package:inventrix/core/result/result.dart';
import 'package:inventrix/features/credit/domain/entities/credit_exposure.dart';
import 'package:inventrix/features/credit/domain/services/credit_limit_resolver.dart';
import 'package:inventrix/features/payments/domain/entities/party_type.dart';
import 'package:inventrix/features/payments/domain/services/party_directory.dart';
import 'package:inventrix/features/payments/domain/usecases/get_party_balance.dart';
import 'package:inventrix/features/settings/domain/repositories/settings_repository.dart';
import 'package:inventrix/shared/domain/value_objects/money.dart';

/// Totals of credit outstanding, credit still available and the parties that
/// are over their limit, for all customers or all suppliers.
///
/// Uses `GetPartyBalance` and `CreditLimitResolver`, so it can never disagree
/// with the credit card or the enforcement. Archived parties are included
/// (money can still be owed). A party whose limit cannot be read (for
/// example a limit in another currency) is skipped from the limit figures but
/// still counts in `outstanding`.
final class GetCreditExposure {
  /// Creates the use case.
  const GetCreditExposure({
    required PartyDirectory parties,
    required GetPartyBalance balances,
    required CreditLimitResolver limits,
    required SettingsRepository settings,
  }) : _parties = parties,
       _balances = balances,
       _limits = limits,
       _settings = settings;

  final PartyDirectory _parties;
  final GetPartyBalance _balances;
  final CreditLimitResolver _limits;
  final SettingsRepository _settings;

  /// Computes the exposure of [type].
  Future<Result<CreditExposure>> call(PartyType type) async {
    final currencyResult = await _settings.getCurrencyConfig();
    final currency = currencyResult.valueOrNull;
    if (currency == null) {
      return Result.failure(currencyResult.failureOrNull!);
    }
    final listResult = await _parties.all(type);
    final parties = listResult.valueOrNull;
    if (parties == null) {
      return Result.failure(listResult.failureOrNull!);
    }
    final zero = Money.zero(
      currencyCode: currency.currencyCode,
      decimalPlaces: currency.decimalPlaces,
    );
    var outstanding = zero;
    var available = zero;
    var withLimit = 0;
    final over = <OverLimitParty>[];
    for (final party in parties) {
      final balanceResult = await _balances(type, party.id);
      final balance = balanceResult.valueOrNull;
      if (balance == null) {
        return Result.failure(balanceResult.failureOrNull!);
      }
      final owed = balance.balance;
      if (owed.isPositive) {
        outstanding += owed;
      }
      final limit = (await _limits.resolve(type, party.id)).valueOrNull?.limit;
      if (limit == null) {
        continue;
      }
      withLimit++;
      final left = limit - owed;
      if (left.isPositive) {
        available += left;
      } else if (left.isNegative) {
        over.add(
          OverLimitParty(
            partyId: party.id,
            partyName: party.name,
            balance: owed,
            limit: limit,
          ),
        );
      }
    }
    over.sort((a, b) => b.overBy.compareTo(a.overBy));
    return Result.success(
      CreditExposure(
        partyType: type,
        outstanding: outstanding,
        availableCredit: available,
        overLimit: over,
        partiesWithLimit: withLimit,
      ),
    );
  }
}
