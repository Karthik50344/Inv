import 'package:equatable/equatable.dart';
import 'package:inventrix/features/payments/domain/entities/payment_plan.dart';
import 'package:inventrix/shared/domain/value_objects/money.dart';

/// Money handed over with one payment method (before change is given).
final class PosPaymentEntry extends Equatable {
  /// Creates an entry.
  const PosPaymentEntry({required this.methodId, required this.received});

  /// The payment method.
  final String methodId;

  /// What the customer handed over with this method.
  final Money received;

  @override
  List<Object?> get props => [methodId, received];
}

/// The outcome of [PosPaymentCalculator.calculate].
final class PosPaymentSummary extends Equatable {
  /// Creates a summary.
  const PosPaymentSummary({
    required this.total,
    required this.tendered,
    required this.applied,
    required this.change,
    required this.balanceDue,
    required this.planLines,
    required this.appliedByMethod,
    required this.receivedByMethod,
    this.problem,
  });

  /// Invoice total.
  final Money total;

  /// Everything the customer handed over (change included).
  final Money tendered;

  /// What settles the invoice: tendered minus change.
  final Money applied;

  /// Cash given back to the customer. Never revenue and never recorded as a
  /// payment.
  final Money change;

  /// What is still unpaid after [applied] (pay later).
  final Money balanceDue;

  /// The payments to record: exactly [applied], one line per method.
  final List<PaymentPlanLine> planLines;

  /// Applied amount per method id.
  final Map<String, Money> appliedByMethod;

  /// Amount handed over per method id, cash change included (for the
  /// receipt).
  final Map<String, Money> receivedByMethod;

  /// Why the payment cannot be taken as entered, if so.
  final String? problem;

  /// The plan handed to the posting use case.
  PaymentPlan get plan => PaymentPlan(planLines);

  /// Whether some of the total stays unpaid.
  bool get hasBalance => balanceDue.isPositive;

  /// Whether the payment is acceptable as entered (a balance may still be
  /// left; whether that is allowed is decided by the caller's rules).
  bool get isValid => problem == null;

  @override
  List<Object?> get props => [
    total,
    tendered,
    applied,
    change,
    balanceDue,
    planLines,
    appliedByMethod,
    receivedByMethod,
    problem,
  ];
}

/// Works out what a counter payment means: how much settles the invoice, how
/// much change is due and how much stays unpaid.
///
/// Rules:
/// * only the **cash** method can be over-tendered; the excess is change.
///   Cards, UPI and the like must not exceed what is still due;
/// * the recorded payments add up to exactly what settles the invoice, so
///   change is never recorded as a payment or as revenue;
/// * the same method entered twice is added together;
/// * anything not covered is the balance (pay later). Whether that is
///   allowed is the caller's decision: `payLaterAllowed`.
abstract final class PosPaymentCalculator {
  /// Calculates the summary for [total] and [entries].
  static PosPaymentSummary calculate({
    required Money total,
    required List<PosPaymentEntry> entries,
    required String cashMethodId,
    bool payLaterAllowed = false,
  }) {
    final zero = total - total;
    PosPaymentSummary invalid(String message) => PosPaymentSummary(
      total: total,
      tendered: zero,
      applied: zero,
      change: zero,
      balanceDue: total,
      planLines: const [],
      appliedByMethod: const {},
      receivedByMethod: const {},
      problem: message,
    );

    final merged = <String, Money>{};
    for (final entry in entries) {
      if (entry.methodId.trim().isEmpty) {
        return invalid('Choose a payment method for every amount.');
      }
      if (entry.received.currencyCode != total.currencyCode ||
          entry.received.decimalPlaces != total.decimalPlaces) {
        return invalid('Payments must be in ${total.currencyCode}.');
      }
      if (entry.received.isNegative) {
        return invalid('An amount cannot be negative.');
      }
      if (entry.received.isZero) {
        continue;
      }
      merged[entry.methodId] =
          (merged[entry.methodId] ?? zero) + entry.received;
    }

    var nonCash = zero;
    var cashReceived = zero;
    merged.forEach((methodId, amount) {
      if (methodId == cashMethodId) {
        cashReceived = amount;
      } else {
        nonCash += amount;
      }
    });

    if (nonCash > total) {
      return invalid(
        'Card, UPI and other non-cash payments cannot be more than the '
        'total. Only cash can be over-tendered.',
      );
    }
    final stillDue = total - nonCash;
    final appliedCash = cashReceived < stillDue ? cashReceived : stillDue;
    final change = cashReceived - appliedCash;
    final applied = nonCash + appliedCash;
    final balance = total - applied;
    final tendered = nonCash + cashReceived;

    final lines = <PaymentPlanLine>[];
    final byMethod = <String, Money>{};
    merged.forEach((methodId, amount) {
      final settle = methodId == cashMethodId ? appliedCash : amount;
      if (settle.isPositive) {
        lines.add(PaymentPlanLine(methodId: methodId, amount: settle));
        byMethod[methodId] = settle;
      }
    });

    String? problem;
    if (balance.isPositive && !payLaterAllowed) {
      problem = 'The amount received is less than the total.';
    }
    return PosPaymentSummary(
      total: total,
      tendered: tendered,
      applied: applied,
      change: change,
      balanceDue: balance,
      planLines: List.unmodifiable(lines),
      appliedByMethod: Map.unmodifiable(byMethod),
      receivedByMethod: Map.unmodifiable(merged),
      problem: problem,
    );
  }
}
