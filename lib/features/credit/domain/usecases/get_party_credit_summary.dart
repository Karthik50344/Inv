import 'package:inventrix/core/result/result.dart';
import 'package:inventrix/core/services/clock.dart';
import 'package:inventrix/features/credit/domain/entities/party_credit_summary.dart';
import 'package:inventrix/features/credit/domain/repositories/credit_repository.dart';
import 'package:inventrix/features/payments/domain/entities/open_invoice.dart';
import 'package:inventrix/features/payments/domain/entities/payment_filter.dart';
import 'package:inventrix/features/payments/domain/entities/party_type.dart';
import 'package:inventrix/features/payments/domain/repositories/payment_repository.dart';
import 'package:inventrix/features/payments/domain/services/invoice_ledger.dart';
import 'package:inventrix/features/payments/domain/usecases/get_party_balance.dart';
import 'package:inventrix/shared/domain/value_objects/money.dart';

/// Builds the credit summary of one customer or supplier from the existing
/// balance, invoice ledger and payment history.
final class GetPartyCreditSummary {
  /// Creates the use case.
  const GetPartyCreditSummary({
    required GetPartyBalance balances,
    required InvoiceLedger ledger,
    required PaymentRepository payments,
    required CreditRepository credits,
    required Clock clock,
  }) : _balances = balances,
       _ledger = ledger,
       _payments = payments,
       _credits = credits,
       _clock = clock;

  final GetPartyBalance _balances;
  final InvoiceLedger _ledger;
  final PaymentRepository _payments;
  final CreditRepository _credits;
  final Clock _clock;

  /// The summary of [partyId].
  Future<Result<PartyCreditSummary>> call(
    PartyType type,
    String partyId,
  ) async {
    final balanceResult = await _balances(type, partyId);
    final balance = balanceResult.valueOrNull;
    if (balance == null) {
      return Result.failure(balanceResult.failureOrNull!);
    }
    final invoicesResult = await _ledger.postedFor(type, partyId);
    final invoices = invoicesResult.valueOrNull;
    if (invoices == null) {
      return Result.failure(invoicesResult.failureOrNull!);
    }
    final paymentsResult = await _payments.search(
      PaymentFilter(partyType: type, partyId: partyId),
    );
    final payments = paymentsResult.valueOrNull;
    if (payments == null) {
      return Result.failure(paymentsResult.failureOrNull!);
    }
    final limitResult = await _credits.limitOf(type, partyId);
    if (limitResult.isFailure) {
      return Result.failure(limitResult.failureOrNull!);
    }
    final overridesResult = await _credits.overridesOf(type, partyId);
    final overrides = overridesResult.valueOrNull;
    if (overrides == null) {
      return Result.failure(overridesResult.failureOrNull!);
    }
    final now = _clock.now();
    final open = invoices.where((i) => i.outstanding.isPositive).toList()
      ..sort((a, b) {
        final byDate = a.invoiceDate.compareTo(b.invoiceDate);
        return byDate != 0
            ? byDate
            : a.displayNumber.compareTo(b.displayNumber);
      });
    return Result.success(
      PartyCreditSummary(
        balance: balance,
        limit: limitResult.valueOrNull,
        overdue: _overdue(open, now, balance.opening),
        openInvoices: open,
        payments: payments,
        overrides: overrides,
      ),
    );
  }

  /// Sum of the outstanding amount of invoices whose due date is before
  /// today (the same day rule as `PaymentStatusCalculator`).
  static Money _overdue(List<OpenInvoice> open, DateTime now, Money like) {
    var total = like - like;
    final today = _day(now);
    for (final invoice in open) {
      final due = invoice.dueDate;
      if (due != null && _day(due).isBefore(today)) {
        total += invoice.outstanding;
      }
    }
    return total;
  }

  static DateTime _day(DateTime value) {
    final utc = value.toUtc();
    return DateTime.utc(utc.year, utc.month, utc.day);
  }
}
