import 'package:equatable/equatable.dart';
import 'package:inventrix/features/sales/domain/entities/sales_invoice.dart';
import 'package:inventrix/shared/domain/value_objects/money.dart';

/// Money handed over with one payment method.
final class ReceiptPayment extends Equatable {
  /// Creates a payment line.
  const ReceiptPayment({required this.methodName, required this.received});

  /// Method name as shown to the customer.
  final String methodName;

  /// What the customer handed over with it (cash may exceed what was due).
  final Money received;

  @override
  List<Object?> get props => [methodName, received];
}

/// Everything a POS receipt needs: the posted invoice plus what happened at
/// the counter. Tendered cash and change are not stored with the invoice
/// (only what settled it is), so they are carried here for the receipt of the
/// sale that was just completed.
final class PosSaleReceipt extends Equatable {
  /// Creates the receipt data.
  const PosSaleReceipt({
    required this.invoice,
    required this.payments,
    required this.tendered,
    required this.change,
    required this.balanceDue,
  });

  /// The posted invoice.
  final SalesInvoice invoice;

  /// Payments as handed over.
  final List<ReceiptPayment> payments;

  /// Total handed over.
  final Money tendered;

  /// Change given back.
  final Money change;

  /// Left unpaid (pay later).
  final Money balanceDue;

  @override
  List<Object?> get props => [invoice, payments, tendered, change, balanceDue];
}
