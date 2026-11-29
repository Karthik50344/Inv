import 'package:inventrix/core/result/result.dart';
import 'package:inventrix/core/services/clock.dart';
import 'package:inventrix/core/services/id_generator.dart';
import 'package:inventrix/core/services/transaction_runner.dart';
import 'package:inventrix/features/credit/domain/repositories/credit_defaults_repository.dart';
import 'package:inventrix/features/credit/domain/services/credit_limit_input.dart';
import 'package:inventrix/features/payments/domain/entities/party_type.dart';
import 'package:inventrix/features/settings/domain/repositories/settings_repository.dart';
import 'package:inventrix/shared/domain/audit/audit_entry.dart';
import 'package:inventrix/shared/domain/audit/audit_log_repository.dart';
import 'package:inventrix/shared/domain/value_objects/money.dart';

/// Reads and changes the default credit limit of customers and of
/// suppliers.
///
/// The default applies to every customer (or supplier) that has no limit
/// of its own and is not set to unlimited. Changing it affects only
/// documents posted afterwards; existing invoices and balances are never
/// touched. Customers and suppliers have separate defaults: what a supplier
/// may be owed is not what a customer may owe.
final class DefaultCreditLimits {
  /// Creates the use case.
  const DefaultCreditLimits({
    required CreditDefaultsRepository defaults,
    required SettingsRepository settings,
    required AuditLogRepository audit,
    required TransactionRunner transactions,
    required IdGenerator ids,
    required Clock clock,
  }) : _defaults = defaults,
       _settings = settings,
       _audit = audit,
       _transactions = transactions,
       _ids = ids,
       _clock = clock;

  final CreditDefaultsRepository _defaults;
  final SettingsRepository _settings;
  final AuditLogRepository _audit;
  final TransactionRunner _transactions;
  final IdGenerator _ids;
  final Clock _clock;

  /// The default limit for [type]; `null` when there is none.
  Future<Result<Money?>> get(PartyType type) => _defaults.defaultLimit(type);

  /// Sets the default limit for [type] from [text]; `null` or blank
  /// removes it (no default: parties without a limit are unlimited).
  Future<Result<void>> set(PartyType type, String? text) =>
      _transactions.runResult(() async {
        final currency = (await _settings.getCurrencyConfig()).getOrThrow();
        final newLimit = CreditLimitInput.parse(currency, text);
        final previous = (await _defaults.defaultLimit(type)).valueOrNull;
        if (previous == newLimit) {
          return;
        }
        (await _defaults.setDefaultLimit(type, newLimit)).getOrThrow();
        final kind = type == PartyType.customer ? 'customers' : 'suppliers';
        (await _audit.record(
          AuditEntry(
            id: _ids.newId(),
            entityType: 'credit_defaults',
            entityId: type.dbName,
            action: newLimit == null
                ? 'default_credit_limit_removed'
                : 'default_credit_limit_set',
            summary: newLimit == null
                ? 'Removed the default credit limit for $kind'
                : 'Set the default credit limit for $kind to $newLimit',
            occurredAt: _clock.now(),
            previousValues: {'creditLimitMinor': previous?.minorUnits},
            newValues: {'creditLimitMinor': newLimit?.minorUnits},
          ),
        )).getOrThrow();
      });
}
