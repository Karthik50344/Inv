import 'package:equatable/equatable.dart';
import 'package:inventrix/shared/domain/value_objects/money.dart';

/// What one side of the business owes, as of now: the customers who owe us
/// or the suppliers we owe.
///
/// Every figure comes from the same sources as the customer and supplier
/// screens: [outstanding] and [advances] from the party balance
/// (`opening + invoices - returns - payments + refunds`), the invoice
/// figures from the invoice ledger and `OverdueCalculator`. Nothing is
/// stored or counted twice.
final class PartyDues extends Equatable {
  /// Creates the figures.
  const PartyDues({
    required this.outstanding,
    required this.advances,
    required this.partyCount,
    required this.overdue,
    required this.overdueInvoiceCount,
    required this.openInvoiceCount,
    required this.partlyPaidInvoiceCount,
    required this.partlyPaidOutstanding,
  });

  /// No dues, in the currency of [zero].
  factory PartyDues.empty(Money zero) => PartyDues(
    outstanding: zero,
    advances: zero,
    partyCount: 0,
    overdue: zero,
    overdueInvoiceCount: 0,
    openInvoiceCount: 0,
    partlyPaidInvoiceCount: 0,
    partlyPaidOutstanding: zero,
  );

  /// Sum of the positive party balances: what is really owed. Advances of
  /// other parties are not netted against it.
  final Money outstanding;

  /// Sum of the credit balances (advances paid, or returns beyond what was
  /// owed), shown apart from [outstanding].
  final Money advances;

  /// Number of parties that owe (or are owed) something.
  final int partyCount;

  /// Outstanding amount of posted invoices whose due date has passed.
  final Money overdue;

  /// Number of overdue invoices.
  final int overdueInvoiceCount;

  /// Number of posted invoices with something still to pay.
  final int openInvoiceCount;

  /// Number of open invoices that already received part of their payment.
  final int partlyPaidInvoiceCount;

  /// What is still to pay on those partly paid invoices.
  final Money partlyPaidOutstanding;

  /// Whether nothing is owed, overdue or held in advance.
  bool get isEmpty =>
      outstanding.isZero &&
      advances.isZero &&
      overdue.isZero &&
      openInvoiceCount == 0;

  @override
  List<Object?> get props => [
    outstanding,
    advances,
    partyCount,
    overdue,
    overdueInvoiceCount,
    openInvoiceCount,
    partlyPaidInvoiceCount,
    partlyPaidOutstanding,
  ];
}
