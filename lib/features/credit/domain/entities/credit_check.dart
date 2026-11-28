import 'package:equatable/equatable.dart';
import 'package:inventrix/features/payments/domain/entities/party_type.dart';
import 'package:inventrix/shared/domain/value_objects/money.dart';

/// How a document relates to a party's credit limit.
enum CreditStatus {
  /// The party has no limit.
  noLimit,

  /// Within the limit and below the warning level.
  ok,

  /// Within the limit but at or above the warning level.
  warning,

  /// Would go over the limit.
  exceeded,
}

/// Result of checking a document against a credit limit.
///
/// For a customer the balance is a receivable (what they owe us); for a
/// supplier it is a payable (what we owe them). The arithmetic is the same;
/// the meaning of the limit is not: see `docs/workflows/credit.md`.
final class CreditCheck extends Equatable {
  /// Creates a check result.
  const CreditCheck({
    required this.partyType,
    required this.partyId,
    required this.partyName,
    required this.limit,
    required this.balance,
    required this.increase,
    required this.status,
  });

  /// Customer or supplier.
  final PartyType partyType;

  /// Party id.
  final String partyId;

  /// Party name.
  final String partyName;

  /// The limit; `null` means no limit.
  final Money? limit;

  /// Balance before the document (negative: the party holds an advance).
  final Money balance;

  /// What the document adds to the balance.
  final Money increase;

  /// Outcome.
  final CreditStatus status;

  /// Balance after the document.
  Money get projected => balance + increase;

  /// Credit still available before the document (never negative); `null`
  /// without a limit.
  Money? get available {
    final limit = this.limit;
    if (limit == null) {
      return null;
    }
    final left = limit - balance;
    return left.isNegative ? limit - limit : left;
  }

  /// Credit that would remain after the document (never negative); `null`
  /// without a limit.
  Money? get availableAfter {
    final limit = this.limit;
    if (limit == null) {
      return null;
    }
    final left = limit - projected;
    return left.isNegative ? limit - limit : left;
  }

  /// How far over the limit the document would take the party (zero if not).
  Money get overBy {
    final limit = this.limit;
    if (limit == null) {
      return increase - increase;
    }
    final over = projected - limit;
    return over.isPositive ? over : limit - limit;
  }

  @override
  List<Object?> get props => [
    partyType,
    partyId,
    partyName,
    limit,
    balance,
    increase,
    status,
  ];
}
