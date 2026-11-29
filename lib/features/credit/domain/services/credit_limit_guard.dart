import 'package:inventrix/core/errors/failure.dart';
import 'package:inventrix/core/result/result.dart';
import 'package:inventrix/core/services/clock.dart';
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

/// Checks a document that adds to a party's balance against the party's
/// credit limit, and records an override when the user allows going over.
///
/// `enforce` is meant to run inside the transaction that posts the document,
/// **before** the document is marked posted (the balance only counts posted
/// invoices, so the document is not yet in it). It throws
/// [FailureException] so the whole posting rolls back.
abstract interface class CreditLimitGuard {
  /// Evaluates without recording anything (for warnings on screen).
  Future<Result<CreditCheck>> preview({
    required PartyType type,
    required String partyId,
    required Money increase,
  });

  /// Enforces the limit for a document of [documentType] (`sales_invoice` /
  /// `purchase_invoice`) with id [documentId] that adds [increase].
  ///
  /// * Within the limit (or no limit): returns the check.
  /// * Over the limit without [override]: throws a [FailureException] with a
  ///   [CreditLimitExceededFailure].
  /// * Over the limit with a valid [override]: records the override and an
  ///   audit entry, then returns the check.
  Future<CreditCheck> enforce({
    required PartyType type,
    required String partyId,
    required Money increase,
    required String documentType,
    required String documentId,
    CreditOverrideRequest? override,
  });
}

/// Production implementation of [CreditLimitGuard].
final class DefaultCreditLimitGuard implements CreditLimitGuard {
  /// Creates the guard.
  const DefaultCreditLimitGuard({
    required GetPartyBalance balances,
    required CreditRepository credits,
    required CreditLimitResolver limits,
    required AuditLogRepository audit,
    required IdGenerator ids,
    required Clock clock,
  }) : _balances = balances,
       _credits = credits,
       _limits = limits,
       _audit = audit,
       _ids = ids,
       _clock = clock;

  final GetPartyBalance _balances;
  final CreditRepository _credits;
  final CreditLimitResolver _limits;
  final AuditLogRepository _audit;
  final IdGenerator _ids;
  final Clock _clock;

  @override
  Future<Result<CreditCheck>> preview({
    required PartyType type,
    required String partyId,
    required Money increase,
  }) async {
    final balanceResult = await _balances(type, partyId);
    final balance = balanceResult.valueOrNull;
    if (balance == null) {
      return Result.failure(balanceResult.failureOrNull!);
    }
    // The own limit, else unlimited, else the default of its kind.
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
        balance: balance.balance,
        increase: increase,
      ),
    );
  }

  @override
  Future<CreditCheck> enforce({
    required PartyType type,
    required String partyId,
    required Money increase,
    required String documentType,
    required String documentId,
    CreditOverrideRequest? override,
  }) async {
    final check = (await preview(
      type: type,
      partyId: partyId,
      increase: increase,
    )).getOrThrow();
    if (check.status != CreditStatus.exceeded) {
      return check;
    }
    final limit = check.limit!;
    if (override == null) {
      throw FailureException(_exceeded(check));
    }
    if (!override.isValid) {
      throw const FailureException(
        ValidationFailure(
          'Give a reason of '
          '${CreditOverrideRequest.minReasonLength}-'
          '${CreditOverrideRequest.maxReasonLength} characters to override '
          'the credit limit.',
        ),
      );
    }
    final now = _clock.now();
    (await _credits.recordOverride(
      CreditOverrideRecord(
        id: _ids.newId(),
        partyIsCustomer: type == PartyType.customer,
        partyId: partyId,
        documentType: documentType,
        documentId: documentId,
        currencyCode: limit.currencyCode,
        limitMinor: limit.minorUnits,
        balanceMinor: check.balance.minorUnits,
        increaseMinor: increase.minorUnits,
        projectedMinor: check.projected.minorUnits,
        reason: override.cleanReason,
        createdAt: now,
      ),
    )).getOrThrow();
    (await _audit.record(
      AuditEntry(
        id: _ids.newId(),
        entityType: type.dbName,
        entityId: partyId,
        action: 'credit_limit_overridden',
        summary:
            'Credit limit of ${check.partyName} overridden for '
            '$documentType $documentId: limit $limit, balance '
            '${check.balance}, document $increase, would become '
            '${check.projected}',
        occurredAt: now,
        reason: override.cleanReason,
        metadata: {
          'documentType': documentType,
          'documentId': documentId,
          'limitMinor': limit.minorUnits,
          'balanceMinor': check.balance.minorUnits,
          'increaseMinor': increase.minorUnits,
          'projectedMinor': check.projected.minorUnits,
          'currency': limit.currencyCode,
        },
      ),
    )).getOrThrow();
    return check;
  }

  CreditLimitExceededFailure _exceeded(CreditCheck check) {
    final isCustomer = check.partyType == PartyType.customer;
    final limit = check.limit!;
    final what = isCustomer
        ? '${check.partyName} would owe ${check.projected} but the credit '
              'limit is $limit (over by ${check.overBy}).'
        : 'We would owe ${check.partyName} ${check.projected} but the '
              'credit limit with this supplier is $limit (over by '
              '${check.overBy}).';
    return CreditLimitExceededFailure(
      what,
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
