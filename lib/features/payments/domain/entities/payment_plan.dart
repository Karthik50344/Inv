import 'package:equatable/equatable.dart';
import 'package:inventrix/shared/domain/value_objects/money.dart';

/// One real payment taken when an invoice is posted: money received (or
/// paid) with one payment method.
final class PaymentPlanLine extends Equatable {
  /// Creates a line.
  const PaymentPlanLine({
    required this.methodId,
    required this.amount,
    this.reference,
  });

  /// The payment method id. "Credit" is never a method: it is simply the
  /// part of the invoice that no line pays.
  final String methodId;

  /// Positive amount of money exchanged.
  final Money amount;

  /// Optional reference (receipt number, UPI id, ...).
  final String? reference;

  @override
  List<Object?> get props => [methodId, amount, reference];
}

/// How an invoice is paid at posting: any number of real payments (cash,
/// UPI, card, ...). Whatever they do not cover stays on the invoice as
/// credit (pay later): no payment, no payment method and no zero-value row
/// exists for it. It is the existing receivable of the invoice.
///
/// `paid + credit = invoice total` always holds because credit is *derived*:
/// `credit = total - paid`.
final class PaymentPlan extends Equatable {
  /// Creates a plan.
  const PaymentPlan(this.lines);

  /// A plan without any payment: the whole invoice is on credit.
  static const PaymentPlan none = PaymentPlan([]);

  /// The payments.
  final List<PaymentPlanLine> lines;

  /// Whether the plan pays nothing.
  bool get isEmpty => lines.isEmpty;

  /// Money paid by all lines (zero in [total]'s currency when empty).
  Money paidTotal(Money total) => Money.sum(
    lines.map((line) => line.amount),
    currencyCode: total.currencyCode,
    decimalPlaces: total.decimalPlaces,
  );

  /// What stays unpaid for an invoice of [total] (the credit amount).
  Money creditFor(Money total) => total - paidTotal(total);

  /// The first reason this plan cannot be used for an invoice of [total],
  /// or `null` when it is valid.
  String? problemFor(Money total) {
    final seen = <String>{};
    for (final line in lines) {
      if (line.methodId.trim().isEmpty) {
        return 'Choose a payment method for every amount.';
      }
      if (line.amount.currencyCode != total.currencyCode ||
          line.amount.decimalPlaces != total.decimalPlaces) {
        return 'Payments must be in ${total.currencyCode}.';
      }
      if (!line.amount.isPositive) {
        return 'Enter an amount greater than zero for every payment, or '
            'remove it.';
      }
      if (!seen.add(line.methodId)) {
        return 'Use each payment method once; add the amounts together.';
      }
    }
    final paid = paidTotal(total);
    if (paid > total) {
      return 'The payments (${paid.toPlainString()}) are more than the '
          'invoice total (${total.toPlainString()}). Extra money from a '
          'customer is recorded as a payment afterwards.';
    }
    return null;
  }

  @override
  List<Object?> get props => [lines];
}
