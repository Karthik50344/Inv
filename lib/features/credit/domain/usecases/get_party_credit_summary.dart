import 'package:inventrix/core/result/result.dart';
import 'package:inventrix/core/services/clock.dart';
import 'package:inventrix/features/credit/domain/entities/party_credit_summary.dart';
import 'package:inventrix/features/credit/domain/repositories/credit_repository.dart';
import 'package:inventrix/features/credit/domain/services/credit_limit_resolver.dart';
import 'package:inventrix/features/payments/domain/entities/party_type.dart';
import 'package:inventrix/features/payments/domain/entities/payment_filter.dart';
import 'package:inventrix/features/payments/domain/repositories/payment_repository.dart';
import 'package:inventrix/features/payments/domain/services/invoice_ledger.dart';
import 'package:inventrix/features/payments/domain/services/overdue_calculator.dart';
import 'package:inventrix/features/payments/domain/usecases/get_party_balance.dart';

/// Builds the credit summary of one customer or supplier from the existing
/// balance, invoice ledger and payment history.
final class GetPartyCreditSummary {
  /// Creates the use case.
  const GetPartyCreditSummary({
    required GetPartyBalance balances,
    required InvoiceLedger ledger,
    required PaymentRepository payments,
    required CreditRepository credits,
    required CreditLimitResolver limits,
    required Clock clock,
  }) : _balances = balances,
       _ledger = ledger,
       _payments = payments,
       _credits = credits,
       _limits = limits,
       _clock = clock;

  final GetPartyBalance _balances;
  final InvoiceLedger _ledger;
  final PaymentRepository _payments;
  final CreditRepository _credits;
  final CreditLimitResolver _limits;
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
    final limitResult = await _limits.resolve(type, partyId);
    final effective = limitResult.valueOrNull;
    if (effective == null) {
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
        limit: effective.limit,
        limitSource: effective.source,
        overdue: OverdueCalculator.overdue(open, now, balance.opening),
        openInvoices: open,
        payments: payments,
        overrides: overrides,
      ),
    );
  }
}
