import 'package:inventrix/core/result/result.dart';
import 'package:inventrix/features/credit/domain/entities/credit_check.dart';
import 'package:inventrix/features/credit/domain/services/credit_limit_resolver.dart';
import 'package:inventrix/features/credit/domain/services/credit_policy.dart';
import 'package:inventrix/features/payments/domain/entities/party_type.dart';
import 'package:inventrix/features/payments/domain/usecases/get_party_balance.dart';
import 'package:inventrix/shared/domain/value_objects/money.dart';

/// Warns when what a customer still owes (or what we still owe a supplier)
/// is over the credit limit.
///
/// The check is made when a **payment** is recorded, not when a sale or
/// purchase is posted: posting confirms the document, and how much is
/// actually left unpaid is only known once the payment is entered. A sale of
/// 5,250 with 250 paid leaves 5,000 owed, and with a limit of 2,000 that is
/// reported. It is a warning only: the invoice already exists and the
/// payment reduces the balance, so a payment is never blocked.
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
