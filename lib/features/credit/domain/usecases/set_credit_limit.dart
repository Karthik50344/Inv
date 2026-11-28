import 'package:inventrix/core/errors/failure.dart';
import 'package:inventrix/core/result/result.dart';
import 'package:inventrix/core/services/clock.dart';
import 'package:inventrix/core/services/id_generator.dart';
import 'package:inventrix/core/services/transaction_runner.dart';
import 'package:inventrix/features/credit/domain/repositories/credit_repository.dart';
import 'package:inventrix/features/payments/domain/entities/party_type.dart';
import 'package:inventrix/features/payments/domain/services/party_directory.dart';
import 'package:inventrix/features/settings/domain/repositories/settings_repository.dart';
import 'package:inventrix/shared/domain/audit/audit_entry.dart';
import 'package:inventrix/shared/domain/audit/audit_log_repository.dart';

/// Sets or removes the credit limit of a customer or supplier.
///
/// The limit only affects documents posted afterwards; existing invoices,
/// payments and balances are never touched, so lowering a limit below the
/// current balance is allowed (further credit is then blocked until the
/// balance falls under it).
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

  /// Largest limit accepted, in the main unit of the currency (keeps minor
  /// units far inside a 64-bit integer).
  static const int maxLimitMajorUnits = 1000000000000;

  /// Sets the limit from [text] (`null` or blank removes it). Zero is a
  /// valid limit and means "no credit".
  Future<Result<void>> call(
    PartyType type,
    String partyId,
    String? text,
  ) => _transactions.runResult(() async {
    final party = (await _parties.get(type, partyId)).getOrThrow();
    final currency = (await _settings.getCurrencyConfig()).getOrThrow();
    final trimmed = text?.trim() ?? '';
    final newLimit = trimmed.isEmpty ? null : currency.parse(trimmed);
    if (trimmed.isNotEmpty && newLimit == null) {
      throw const FailureException(
        ValidationFailure('Enter the credit limit as a number, like 5000.00.'),
      );
    }
    if (newLimit != null) {
      if (newLimit.isNegative) {
        throw const FailureException(
          ValidationFailure('The credit limit cannot be negative.'),
        );
      }
      final divisor = BigInt.from(10).pow(currency.decimalPlaces).toInt();
      if (newLimit.minorUnits ~/ divisor > maxLimitMajorUnits) {
        throw const FailureException(
          ValidationFailure('That credit limit is too large.'),
        );
      }
    }
    // A stored limit in another currency fails to read; setting a new one
    // must still be possible, so a failure here only means "no readable old
    // limit".
    final previous = (await _credits.limitOf(type, partyId)).valueOrNull;
    if (previous == newLimit) {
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
            ? 'Removed the credit limit of ${party.name}'
            : 'Set the credit limit of ${party.name} to $newLimit',
        occurredAt: _clock.now(),
        previousValues: {'creditLimitMinor': previous?.minorUnits},
        newValues: {'creditLimitMinor': newLimit?.minorUnits},
      ),
    )).getOrThrow();
  });
}
