import 'package:inventrix/core/errors/failure.dart';
import 'package:inventrix/core/result/result.dart';
import 'package:inventrix/core/services/clock.dart';
import 'package:inventrix/features/dashboard/domain/entities/party_dues.dart';
import 'package:inventrix/features/payments/domain/entities/party_type.dart';
import 'package:inventrix/features/payments/domain/services/invoice_ledger.dart';
import 'package:inventrix/features/payments/domain/services/overdue_calculator.dart';
import 'package:inventrix/features/payments/domain/services/party_directory.dart';
import 'package:inventrix/features/payments/domain/usecases/get_party_balance.dart';
import 'package:inventrix/features/settings/domain/repositories/settings_repository.dart';

/// What all customers owe us, or what we owe all suppliers, as of now.
///
/// Built only from the figures the customer and supplier screens use: the
/// party balance for the amounts owed and held in advance, the invoice
/// ledger for open, partly paid and overdue invoices, and
/// `OverdueCalculator` for "overdue". So the dashboard, the outstanding
/// reports and the party detail screens always agree.
final class GetPartyDues {
  /// Creates the use case.
  const GetPartyDues({
    required PartyDirectory parties,
    required GetPartyBalance balances,
    required InvoiceLedger ledger,
    required SettingsRepository settings,
    required Clock clock,
  }) : _parties = parties,
       _balances = balances,
       _ledger = ledger,
       _settings = settings,
       _clock = clock;

  final PartyDirectory _parties;
  final GetPartyBalance _balances;
  final InvoiceLedger _ledger;
  final SettingsRepository _settings;
  final Clock _clock;

  /// The dues of every customer ([PartyType.customer]) or supplier.
  Future<Result<PartyDues>> call(PartyType type) async {
    try {
      final currency = (await _settings.getCurrencyConfig()).getOrThrow();
      final zero = currency.zero();
      final balances = (await _balances.outstanding(type)).getOrThrow();
      var outstanding = zero;
      var advances = zero;
      var owing = 0;
      for (final b in balances) {
        if (b.balance.isPositive) {
          outstanding += b.balance;
          owing++;
        } else if (b.balance.isNegative) {
          advances += b.balance.abs();
          owing++;
        }
      }

      final now = _clock.now();
      final parties = (await _parties.all(type)).getOrThrow();
      var overdue = zero;
      var overdueCount = 0;
      var openCount = 0;
      var partlyCount = 0;
      var partlyOutstanding = zero;
      for (final party in parties) {
        final invoices = (await _ledger.postedFor(type, party.id)).getOrThrow();
        for (final invoice in invoices) {
          // Other-currency invoices are left out of every balance too.
          if (invoice.total.currencyCode != zero.currencyCode ||
              invoice.total.decimalPlaces != zero.decimalPlaces ||
              !invoice.outstanding.isPositive) {
            continue;
          }
          openCount++;
          if (OverdueCalculator.isOverdue(invoice, now)) {
            overdueCount++;
            overdue += invoice.outstanding;
          }
          if (invoice.cashHeld.isPositive) {
            partlyCount++;
            partlyOutstanding += invoice.outstanding;
          }
        }
      }
      return Result.success(
        PartyDues(
          outstanding: outstanding,
          advances: advances,
          partyCount: owing,
          overdue: overdue,
          overdueInvoiceCount: overdueCount,
          openInvoiceCount: openCount,
          partlyPaidInvoiceCount: partlyCount,
          partlyPaidOutstanding: partlyOutstanding,
        ),
      );
    } on FailureException catch (error) {
      return Result.failure(error.failure);
    }
  }
}
