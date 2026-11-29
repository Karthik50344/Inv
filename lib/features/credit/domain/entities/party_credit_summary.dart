import 'package:equatable/equatable.dart';
import 'package:inventrix/features/credit/domain/entities/credit_override.dart';
import 'package:inventrix/features/credit/domain/entities/effective_credit_limit.dart';
import 'package:inventrix/features/payments/domain/entities/open_invoice.dart';
import 'package:inventrix/features/payments/domain/entities/party_balance.dart';
import 'package:inventrix/features/payments/domain/entities/payment.dart';
import 'package:inventrix/shared/domain/value_objects/money.dart';

/// Everything the credit card of a customer or supplier shows, built from
/// the same figures as the balance (nothing is stored or counted twice).
final class PartyCreditSummary extends Equatable {
  /// Creates a summary.
  const PartyCreditSummary({
    required this.balance,
    required this.limit,
    required this.overdue,
    required this.openInvoices,
    required this.payments,
    required this.overrides,
    this.limitSource = CreditLimitSource.none,
  });

  /// The ledger figures.
  final PartyBalance balance;

  /// The credit limit that applies; `null` means no limit.
  final Money? limit;

  /// Where [limit] comes from: the party's own limit, the default, or an
  /// explicit "unlimited".
  final CreditLimitSource limitSource;

  /// Outstanding amount of posted invoices whose due date has passed.
  /// The opening balance has no due date and is not counted here.
  final Money overdue;

  /// Posted invoices with something still to pay, oldest first.
  final List<OpenInvoice> openInvoices;

  /// Payments and refunds, newest first (reversed ones excluded).
  final List<Payment> payments;

  /// Credit-limit overrides recorded for this party, newest first.
  final List<CreditOverrideRecord> overrides;

  /// Total of posted invoices.
  Money get totalInvoiced => balance.invoiced;

  /// Money exchanged net of refunds: payments received from a customer (paid
  /// to a supplier) minus refunds.
  Money get totalPaid => balance.payments - balance.refunds;

  /// What is owed (never negative).
  Money get outstanding {
    final value = balance.balance;
    return value.isNegative ? value - value : value;
  }

  /// Advance payment held (never negative): the party has paid more than was
  /// invoiced, or a return exceeds what they owed.
  Money get advance {
    final value = balance.balance;
    return value.isNegative ? value.negate() : value - value;
  }

  /// Credit still available (never negative); `null` without a limit.
  Money? get available {
    final limit = this.limit;
    if (limit == null) {
      return null;
    }
    final left = limit - balance.balance;
    return left.isNegative ? limit - limit : left;
  }

  /// How far the balance is over the limit (zero if not).
  Money get overLimitBy {
    final limit = this.limit;
    if (limit == null) {
      return outstanding - outstanding;
    }
    final over = balance.balance - limit;
    return over.isPositive ? over : limit - limit;
  }

  /// Whether the balance is already over the limit (for example because the
  /// limit was lowered).
  bool get isOverLimit => overLimitBy.isPositive;

  @override
  List<Object?> get props => [
    balance,
    limit,
    limitSource,
    overdue,
    openInvoices,
    payments,
    overrides,
  ];
}
