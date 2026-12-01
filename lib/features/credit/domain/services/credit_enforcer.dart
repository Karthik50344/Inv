import 'package:inventrix/core/errors/failure.dart';
import 'package:inventrix/core/result/result.dart';
import 'package:inventrix/core/services/id_generator.dart';
import 'package:inventrix/features/credit/domain/entities/credit_check.dart';
import 'package:inventrix/features/credit/domain/entities/credit_override.dart';
import 'package:inventrix/features/credit/domain/repositories/credit_repository.dart';
import 'package:inventrix/features/credit/domain/services/credit_limit_resolver.dart';
import 'package:inventrix/features/credit/domain/services/credit_policy.dart';
import 'package:inventrix/features/payments/domain/entities/party_type.dart';
import 'package:inventrix/features/payments/domain/usecases/get_party_balance.dart';
import 'package:inventrix/shared/domain/audit/audit_entry.dart';
import 'package:inventrix/shared/domain/audit/audit_log_repository.dart';
import 'package:inventrix/shared/domain/value_objects/money.dart';

/// The one place that applies a credit limit when a sale or purchase is
/// posted (see `docs/workflows/credit.md`, "When the limit is checked").
///
/// What is measured is the **unpaid part of the document**: the document
/// total minus what is paid at posting. The party's current balance already
/// contains any advance it holds, so an advance is never counted twice:
///
/// `projected = balance + unpaid`
///
/// * No limit, "unlimited" or a document that adds nothing: always allowed.
/// * `projected <= limit` (exactly at the limit included): allowed; from 80 %
///   of the limit the preview reports a warning.
/// * `projected > limit`: refused with [CreditLimitExceededFailure] unless an
///   override with a reason is given. The override and its audit entry are
///   written by [enforce] in the caller's transaction, so they exist if and
///   only if the document is posted.
///
/// Payments, refunds, reversals and returns never call this: they correct
/// existing money and are never blocked by a limit.
final class CreditEnforcer {
  /// Creates the enforcer.
  const CreditEnforcer({
    required GetPartyBalance balances,
    required CreditLimitResolver limits,
    required CreditRepository credits,
    required AuditLogRepository audit,
    required IdGenerator ids,
  }) : _balances = balances,
       _limits = limits,
       _credits = credits,
       _audit = audit,
       _ids = ids;

  final GetPartyBalance _balances;
  final CreditLimitResolver _limits;
  final CreditRepository _credits;
  final AuditLogRepository _audit;
  final IdGenerator _ids;

  /// Evaluates a document that leaves [unpaid] outstanding. Nothing is
  /// recorded; used by screens to preview and by [enforce].
  Future<Result<CreditCheck>> preview({
    required PartyType type,
    required String partyId,
    required Money unpaid,
  }) async {
    final balanceResult = await _balances(type, partyId);
    final balance = balanceResult.valueOrNull;
    if (balance == null) {
      return Result.failure(balanceResult.failureOrNull!);
    }
    final current = balance.balance;
    if (unpaid.currencyCode != current.currencyCode ||
        unpaid.decimalPlaces != current.decimalPlaces) {
      return Result.failure(
        ValidationFailure(
          'This document is in ${unpaid.currencyCode}, but amounts are '
          'kept in ${current.currencyCode}. Create it again.',
        ),
      );
    }
    if (unpaid.isNegative) {
      return const Result.failure(
        ValidationFailure('The unpaid amount cannot be negative.'),
      );
    }
    // The own limit, else unlimited, else the default of its kind. A limit
    // in another currency fails here instead of reading as "no limit".
    final limitResult = await _limits.resolve(type, partyId);
    final effective = limitResult.valueOrNull;
    if (effective == null) {
      return Result.failure(limitResult.failureOrNull!);
    }
    return Result.success(
      CreditPolicy.evaluate(
        partyType: type,
        partyId: partyId,
        partyName: balance.partyName,
        limit: effective.limit,
        balance: current,
        increase: unpaid,
      ),
    );
  }

  /// Applies the limit to a document about to be posted. Call it **before**
  /// the document counts in the balance, inside the posting transaction.
  ///
  /// Throws a [FailureException] with [CreditLimitExceededFailure] when the
  /// limit would be exceeded and no [override] is given, and with
  /// [ValidationFailure] when the reason is not 5-200 characters. When a
  /// valid override is needed it is stored (append-only) and audited here.
  Future<void> enforce({
    required PartyType type,
    required String partyId,
    required String documentType,
    required String documentId,
    required Money unpaid,
    required DateTime at,
    CreditOverrideRequest? override,
  }) async {
    final check = (await preview(
      type: type,
      partyId: partyId,
      unpaid: unpaid,
    )).getOrThrow();
    if (check.status != CreditStatus.exceeded) {
      return;
    }
    final limit = check.limit!;
    final request = override;
    if (request == null) {
      throw FailureException(_exceeded(check, limit));
    }
    if (!request.isValid) {
      final message =
          'Give a reason of ${CreditOverrideRequest.minReasonLength}-'
          '${CreditOverrideRequest.maxReasonLength} characters to go over '
          'the credit limit.';
      throw FailureException(
        ValidationFailure(message, fieldErrors: {'reason': message}),
      );
    }
    (await _credits.recordOverride(
      CreditOverrideRecord(
        id: _ids.newId(),
        partyIsCustomer: type == PartyType.customer,
        partyId: partyId,
        documentType: documentType,
        documentId: documentId,
        currencyCode: unpaid.currencyCode,
        limitMinor: limit.minorUnits,
        balanceMinor: check.balance.minorUnits,
        increaseMinor: unpaid.minorUnits,
        projectedMinor: check.projected.minorUnits,
        reason: request.cleanReason,
        createdAt: at,
      ),
    )).getOrThrow();
    (await _audit.record(
      AuditEntry(
        id: _ids.newId(),
        entityType: documentType,
        entityId: documentId,
        action: 'credit_limit_overridden',
        summary:
            '${type.label} ${check.partyName}: credit limit '
            '${limit.toPlainString()} overridden; '
            '${check.balance.toPlainString()} owed + '
            '${unpaid.toPlainString()} new credit = '
            '${check.projected.toPlainString()} '
            '(over by ${check.overBy.toPlainString()}).',
        occurredAt: at,
        reason: request.cleanReason,
        previousValues: {'balanceMinor': check.balance.minorUnits},
        newValues: {'projectedMinor': check.projected.minorUnits},
        metadata: {
          'partyType': type.dbName,
          'partyId': partyId,
          'limitMinor': limit.minorUnits,
          'newCreditMinor': unpaid.minorUnits,
          'overByMinor': check.overBy.minorUnits,
          'currency': unpaid.currencyCode,
        },
      ),
    )).getOrThrow();
  }

  CreditLimitExceededFailure _exceeded(CreditCheck check, Money limit) {
    final isCustomer = check.partyType == PartyType.customer;
    final owed = isCustomer
        ? '${check.partyName} would owe'
        : 'We would owe ${check.partyName}';
    return CreditLimitExceededFailure(
      '$owed ${check.projected.toPlainString()} after this document, over '
      'the credit limit of ${limit.toPlainString()} by '
      '${check.overBy.toPlainString()}. Approve it with a reason to '
      'continue.',
      partyIsCustomer: isCustomer,
      partyName: check.partyName,
      currencyCode: limit.currencyCode,
      decimalPlaces: limit.decimalPlaces,
      limitMinor: limit.minorUnits,
      balanceMinor: check.balance.minorUnits,
      increaseMinor: check.increase.minorUnits,
    );
  }
}
