import 'package:equatable/equatable.dart';
import 'package:inventrix/features/payments/domain/entities/party_type.dart';
import 'package:inventrix/shared/domain/value_objects/money.dart';

/// One party that is over its credit limit.
final class OverLimitParty extends Equatable {
  /// Creates an entry.
  const OverLimitParty({
    required this.partyId,
    required this.partyName,
    required this.balance,
    required this.limit,
  });

  /// Party id.
  final String partyId;

  /// Party name.
  final String partyName;

  /// What is owed (positive).
  final Money balance;

  /// The limit that applies.
  final Money limit;

  /// How far over the limit the party is.
  Money get overBy => balance - limit;

  @override
  List<Object?> get props => [partyId, partyName, balance, limit];
}

/// Credit exposure of all customers or all suppliers, from the same balances
/// and limits as everything else (nothing is stored).
final class CreditExposure extends Equatable {
  /// Creates the figures.
  const CreditExposure({
    required this.partyType,
    required this.outstanding,
    required this.availableCredit,
    required this.overLimit,
    required this.partiesWithLimit,
  });

  /// Customers (receivables) or suppliers (payables).
  final PartyType partyType;

  /// Sum of the positive balances: credit outstanding.
  final Money outstanding;

  /// Sum, over parties that have a limit, of `limit - balance` (never
  /// negative per party): the credit that can still be used.
  final Money availableCredit;

  /// Parties over their limit, largest excess first.
  final List<OverLimitParty> overLimit;

  /// How many parties have a limit.
  final int partiesWithLimit;

  @override
  List<Object?> get props => [
    partyType,
    outstanding,
    availableCredit,
    overLimit,
    partiesWithLimit,
  ];
}
