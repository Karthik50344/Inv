import 'dart:convert';

import 'package:equatable/equatable.dart';
import 'package:inventrix/features/pos/domain/receipt/pos_sale_receipt.dart';
import 'package:inventrix/shared/domain/value_objects/money.dart';

/// What happened at the counter for one sale, kept so the receipt can be
/// printed again later with the same payment lines, cash received and change.
///
/// This is display information only. The ledger keeps what settled the
/// invoice (the payments); change is never part of it.
final class PosReceiptExtras extends Equatable {
  /// Creates the record.
  const PosReceiptExtras({
    required this.invoiceId,
    required this.number,
    required this.totalMinor,
    required this.payments,
    required this.tenderedMinor,
    required this.changeMinor,
    required this.balanceMinor,
    required this.savedAtMs,
  });

  /// Builds the record of a completed sale.
  factory PosReceiptExtras.of(PosSaleReceipt sale, {required int savedAtMs}) =>
      PosReceiptExtras(
        invoiceId: sale.invoice.id,
        number: sale.invoice.displayNumber,
        totalMinor: sale.invoice.totals.total.minorUnits,
        payments: [
          for (final p in sale.payments)
            (name: p.methodName, minor: p.received.minorUnits),
        ],
        tenderedMinor: sale.tendered.minorUnits,
        changeMinor: sale.change.minorUnits,
        balanceMinor: sale.balanceDue.minorUnits,
        savedAtMs: savedAtMs,
      );

  /// Reads a record written by [encode]; `null` if it is damaged.
  static PosReceiptExtras? decode(String text) {
    try {
      final j = jsonDecode(text);
      if (j is! Map<String, dynamic>) {
        return null;
      }
      return PosReceiptExtras(
        invoiceId: j['id'] as String,
        number: j['no'] as String,
        totalMinor: j['total'] as int,
        payments: [
          for (final p in (j['pay'] as List<dynamic>))
            (
              name: (p as Map<String, dynamic>)['n'] as String,
              minor: p['m'] as int,
            ),
        ],
        tenderedMinor: j['tendered'] as int,
        changeMinor: j['change'] as int,
        balanceMinor: j['balance'] as int,
        savedAtMs: j['at'] as int,
      );
    } on Object {
      return null;
    }
  }

  /// The invoice.
  final String invoiceId;

  /// Receipt number as printed.
  final String number;

  /// Invoice total (for lists).
  final int totalMinor;

  /// Payments as handed over.
  final List<({String name, int minor})> payments;

  /// Total handed over.
  final int tenderedMinor;

  /// Change given.
  final int changeMinor;

  /// Left unpaid.
  final int balanceMinor;

  /// When the sale was completed (epoch ms).
  final int savedAtMs;

  /// JSON text for storage.
  String encode() => jsonEncode({
    'id': invoiceId,
    'no': number,
    'total': totalMinor,
    'pay': [
      for (final p in payments) {'n': p.name, 'm': p.minor},
    ],
    'tendered': tenderedMinor,
    'change': changeMinor,
    'balance': balanceMinor,
    'at': savedAtMs,
  });

  /// The receipt data again, in the currency of [total].
  List<ReceiptPayment> paymentsIn(Money total) => [
    for (final p in payments)
      ReceiptPayment(
        methodName: p.name,
        received: Money.fromMinor(
          p.minor,
          currencyCode: total.currencyCode,
          decimalPlaces: total.decimalPlaces,
        ),
      ),
  ];

  @override
  List<Object?> get props => [
    invoiceId,
    number,
    totalMinor,
    payments,
    tenderedMinor,
    changeMinor,
    balanceMinor,
    savedAtMs,
  ];
}

/// A POS cart that has not been paid yet, so it survives closing the app.
final class PosCartDraft extends Equatable {
  /// Creates a draft.
  const PosCartDraft({this.customerId, this.lines = const []});

  /// Reads a draft written by [encode]; `null` when missing or damaged.
  static PosCartDraft? decode(String? text) {
    if (text == null || text.isEmpty) {
      return null;
    }
    try {
      final j = jsonDecode(text);
      if (j is! Map<String, dynamic>) {
        return null;
      }
      return PosCartDraft(
        customerId: j['c'] as String?,
        lines: [
          for (final l in (j['l'] as List<dynamic>))
            (
              productId: (l as Map<String, dynamic>)['p'] as String,
              quantity: l['q'] as String,
              unitPrice: l['u'] as String,
              discountKind: l['k'] as String,
              discountValue: l['v'] as String,
            ),
        ],
      );
    } on Object {
      return null;
    }
  }

  /// Registered customer, `null` for walk-in.
  final String? customerId;

  /// The lines, as typed.
  final List<
    ({
      String productId,
      String quantity,
      String unitPrice,
      String discountKind,
      String discountValue,
    })
  >
  lines;

  /// JSON text for storage.
  String encode() => jsonEncode({
    'c': customerId,
    'l': [
      for (final l in lines)
        {
          'p': l.productId,
          'q': l.quantity,
          'u': l.unitPrice,
          'k': l.discountKind,
          'v': l.discountValue,
        },
    ],
  });

  @override
  List<Object?> get props => [customerId, lines];
}
