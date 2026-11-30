import 'package:inventrix/features/credit/domain/entities/credit_check.dart';
import 'package:inventrix/features/payments/domain/entities/party_type.dart';
import 'package:inventrix/shared/domain/value_objects/money.dart';

/// The credit-limit rule. Pure integer arithmetic on [Money].
///
/// * `projected = balance + increase`, where `balance` is the party's
///   current balance (negative when they hold an advance) and `increase` is
///   what the new document adds.
/// * No limit (`null`): never blocks. A limit of zero means "no credit":
///   anything that would leave a positive balance is over the limit.
/// * Exceeded: `increase > 0` and `projected > limit`. A document that adds
///   nothing is never blocked, even if the limit was lowered below the
///   current balance afterwards; existing balances are never changed.
/// * Warning: within the limit, `limit > 0` and `projected >= 80 %` of it.
///
/// A payment is evaluated by [evaluateAfterPayment]: what would still be
/// owed after it is compared with the limit.
abstract final class CreditPolicy {
  /// Warning level in percent of the limit.
  static const int warningPercent = 80;

  /// Evaluates a document that adds [increase].
  static CreditCheck evaluate({
    required PartyType partyType,
    required String partyId,
    required String partyName,
    required Money? limit,
    required Money balance,
    required Money increase,
  }) {
    final CreditStatus status;
    if (limit == null) {
      status = CreditStatus.noLimit;
    } else {
      final projected = balance + increase;
      if (increase.isPositive && projected > limit) {
        status = CreditStatus.exceeded;
      } else if (limit.isPositive &&
          projected.minorUnits * 100 >= limit.minorUnits * warningPercent) {
        status = CreditStatus.warning;
      } else {
        status = CreditStatus.ok;
      }
    }
    return CreditCheck(
      partyType: partyType,
      partyId: partyId,
      partyName: partyName,
      limit: limit,
      balance: balance,
      increase: increase,
      status: status,
    );
  }

  /// Evaluates what is still owed after a payment of [payment].
  ///
  /// `projected = balance - payment`. With a limit, the result is
  /// `exceeded` when `projected > limit` (a limit of zero means "no
  /// credit", so anything still owed is over it), `warning` when it is
  /// within the limit but at or above the warning level, otherwise `ok`.
  /// The check's `increase` is the payment, negated.
  static CreditCheck evaluateAfterPayment({
    required PartyType partyType,
    required String partyId,
    required String partyName,
    required Money? limit,
    required Money balance,
    required Money payment,
  }) {
    final projected = balance - payment;
    final CreditStatus status;
    if (limit == null) {
      status = CreditStatus.noLimit;
    } else if (projected > limit) {
      status = CreditStatus.exceeded;
    } else if (limit.isPositive &&
        projected.minorUnits * 100 >= limit.minorUnits * warningPercent) {
      status = CreditStatus.warning;
    } else {
      status = CreditStatus.ok;
    }
    return CreditCheck(
      partyType: partyType,
      partyId: partyId,
      partyName: partyName,
      limit: limit,
      balance: balance,
      increase: payment.negate(),
      status: status,
    );
  }
}
