import 'package:inventrix/core/result/result.dart';
import 'package:inventrix/core/services/clock.dart';
import 'package:inventrix/core/services/id_generator.dart';
import 'package:inventrix/core/services/transaction_runner.dart';
import 'package:inventrix/features/credit/domain/repositories/credit_repository.dart';
import 'package:inventrix/features/credit/domain/services/credit_limit_input.dart';
import 'package:inventrix/features/payments/domain/entities/party_type.dart';
import 'package:inventrix/features/payments/domain/services/party_directory.dart';
import 'package:inventrix/features/settings/domain/repositories/settings_repository.dart';
import 'package:inventrix/shared/domain/audit/audit_entry.dart';
import 'package:inventrix/shared/domain/audit/audit_log_repository.dart';

/// Sets or removes the own credit limit of a customer or supplier.
///
/// A party is in one of three states: it follows the default limit of its
/// kind (no limit of its own), it has a limit of its own, or it is
/// explicitly unlimited. The limit only affects documents posted
/// afterwards; existing invoices, payments and balances are never touched,
/// so lowering a limit below the current balance is allowed (further credit
/// is then blocked until the balance falls under it).
final class SetCreditLimit {
  /// Creates the use case.
  const SetCreditLimit({
    required CreditRepository credits,
    required PartyDirectory parties,
    required SettingsRepository settings,
    required AuditLogRepository audit,
    required TransactionRunner transactions,
    required IdGenerator ids,
    required Clock clock,
  }) : _credits = credits,
       _parties = parties,
       _settings = settings,
       _audit = audit,
       _transactions = transactions,
       _ids = ids,
       _clock = clock;

  final CreditRepository _credits;
  final PartyDirectory _parties;
  final SettingsRepository _settings;
  final AuditLogRepository _audit;
  final TransactionRunner _transactions;
  final IdGenerator _ids;
  final Clock _clock;

  /// Largest limit accepted, in the main unit of the currency.
  static const int maxLimitMajorUnits = CreditLimitInput.maxLimitMajorUnits;

  /// Sets the own limit from [text]. `null` or blank removes it, so the
  /// party follows the default limit again. Zero is a valid limit and means
  /// "no credit".
  Future<Result<void>> call(
    PartyType type,
    String partyId,
    String? text,
  ) => _transactions.runResult(() async {
    final party = (await _parties.get(type, partyId)).getOrThrow();
    final currency = (await _settings.getCurrencyConfig()).getOrThrow();
    final newLimit = CreditLimitInput.parse(currency, text);
    // A stored limit in another currency fails to read; setting a new one
    // must still be possible, so a failure here only means "no readable old
    // limit".
    final previous = (await _credits.limitOf(type, partyId)).valueOrNull;
    final wasUnlimited =
        (await _credits.isUnlimited(type, partyId)).valueOrNull ?? false;
    if (previous == newLimit && !wasUnlimited) {
      return;
    }
    (await _credits.setLimit(type, partyId, newLimit)).getOrThrow();
    (await _audit.record(
      AuditEntry(
        id: _ids.newId(),
        entityType: type.dbName,
        entityId: partyId,
        action: newLimit == null ? 'credit_limit_removed' : 'credit_limit_set',
        summary: newLimit == null
            ? 'Removed the own credit limit of ${party.name} '
                  '(the default limit applies)'
            : 'Set the credit limit of ${party.name} to $newLimit',
        occurredAt: _clock.now(),
        previousValues: {
          'creditLimitMinor': previous?.minorUnits,
          'unlimited': wasUnlimited,
        },
        newValues: {
          'creditLimitMinor': newLimit?.minorUnits,
          'unlimited': false,
        },
      ),
    )).getOrThrow();
  });

  /// Marks the party unlimited, whatever the default limit is.
  Future<Result<void>> unlimited(PartyType type, String partyId) =>
      _transactions.runResult(() async {
        final party = (await _parties.get(type, partyId)).getOrThrow();
        final wasUnlimited =
            (await _credits.isUnlimited(type, partyId)).valueOrNull ?? false;
        if (wasUnlimited) {
          return;
        }
        final previous = (await _credits.limitOf(type, partyId)).valueOrNull;
        (await _credits.setUnlimited(type, partyId)).getOrThrow();
        (await _audit.record(
          AuditEntry(
            id: _ids.newId(),
            entityType: type.dbName,
            entityId: partyId,
            action: 'credit_limit_unlimited',
            summary: 'Set ${party.name} to unlimited credit',
            occurredAt: _clock.now(),
            previousValues: {
              'creditLimitMinor': previous?.minorUnits,
              'unlimited': false,
            },
            newValues: const {'creditLimitMinor': null, 'unlimited': true},
          ),
        )).getOrThrow();
      });
}
