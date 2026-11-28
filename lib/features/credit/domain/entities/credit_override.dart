import 'package:equatable/equatable.dart';

/// The user's decision to go over a credit limit for one document.
final class CreditOverrideRequest extends Equatable {
  /// Creates a request.
  const CreditOverrideRequest({required this.reason});

  /// Why the limit is being overridden (required).
  final String reason;

  /// Shortest accepted reason.
  static const int minReasonLength = 5;

  /// Longest accepted reason.
  static const int maxReasonLength = 200;

  /// The reason without surrounding or repeated spaces.
  String get cleanReason => reason.trim().replaceAll(RegExp(r'\s+'), ' ');

  /// Whether the reason is acceptable.
  bool get isValid =>
      cleanReason.length >= minReasonLength &&
      cleanReason.length <= maxReasonLength;

  @override
  List<Object?> get props => [reason];
}

/// A recorded override (append-only).
final class CreditOverrideRecord extends Equatable {
  /// Creates a record.
  const CreditOverrideRecord({
    required this.id,
    required this.partyIsCustomer,
    required this.partyId,
    required this.documentType,
    required this.documentId,
    required this.currencyCode,
    required this.limitMinor,
    required this.balanceMinor,
    required this.increaseMinor,
    required this.projectedMinor,
    required this.reason,
    required this.createdAt,
  });

  /// Record id.
  final String id;

  /// Customer (`true`) or supplier (`false`).
  final bool partyIsCustomer;

  /// Party id.
  final String partyId;

  /// `sales_invoice` or `purchase_invoice`.
  final String documentType;

  /// The invoice the override allowed.
  final String documentId;

  /// Currency of the figures.
  final String currencyCode;

  /// Limit at the time.
  final int limitMinor;

  /// Balance before the document.
  final int balanceMinor;

  /// What the document added.
  final int increaseMinor;

  /// Balance after the document.
  final int projectedMinor;

  /// The reason given.
  final String reason;

  /// When (UTC).
  final DateTime createdAt;

  @override
  List<Object?> get props => [
    id,
    partyIsCustomer,
    partyId,
    documentType,
    documentId,
    currencyCode,
    limitMinor,
    balanceMinor,
    increaseMinor,
    projectedMinor,
    reason,
    createdAt,
  ];
}
