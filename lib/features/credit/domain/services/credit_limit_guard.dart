import 'package:inventrix/core/result/result.dart';
import 'package:inventrix/features/credit/domain/entities/credit_check.dart';
import 'package:inventrix/features/credit/domain/services/credit_limit_resolver.dart';
import 'package:inventrix/features/credit/domain/services/credit_policy.dart';
import 'package:inventrix/features/payments/domain/entities/party_type.dart';
import 'package:inventrix/features/payments/domain/usecases/get_party_balance.dart';
import 'package:inventrix/shared/domain/value_objects/money.dart';

/// Informational: what a customer still owes (or what we still owe a
/// supplier) after a payment, against the credit limit.
///
/// This only feeds the banner of the payment form. The limit itself is
/// **enforced when a sale or purchase is posted** (`CreditEnforcer`, see
/// `docs/workflows/credit.md`). A payment is never blocked by a limit: it
/// only reduces what is owed.
abstract interface class CreditLimitGuard {
  /// Evaluates the balance of [partyId] after a payment of [payment].
  ///
  /// Pass the amount being typed to see the result before saving, or zero
  /// once the payment is recorded (the balance then already contains it).
  /// Nothing is recorded.
  Future<Result<CreditCheck>> previewPayment({
    required PartyType type,
    required String partyId,
    required Money payment,
  });
}

/// Production implementation of [CreditLimitGuard].
final class DefaultCreditLimitGuard implements CreditLimitGuard {
  /// Creates the guard.
  const DefaultCreditLimitGuard({
    required GetPartyBalance balances,
    required CreditLimitResolver limits,
  }) : _balances = balances,
       _limits = limits;

  final GetPartyBalance _balances;
  final CreditLimitResolver _limits;

  @override
  Future<Result<CreditCheck>> previewPayment({
    required PartyType type,
    required String partyId,
    required Money payment,
  }) async {
    final balanceResult = await _balances(type, partyId);
    final balance = balanceResult.valueOrNull;
    if (balance == null) {
      return Result.failure(balanceResult.failureOrNull!);
    }
    // The own limit, else unlimited, else the default of its kind.
    final limitResult = await _limits.resolve(type, partyId);
    final effective = limitResult.valueOrNull;
    if (effective == null) {
      return Result.failure(limitResult.failureOrNull!);
    }
    return Result.success(
      CreditPolicy.evaluateAfterPayment(
        partyType: type,
        partyId: partyId,
        partyName: balance.partyName,
        limit: effective.limit,
        balance: balance.balance,
        payment: payment,
      ),
    );
  }
}
