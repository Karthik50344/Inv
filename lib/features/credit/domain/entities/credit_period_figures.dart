import 'package:equatable/equatable.dart';
import 'package:inventrix/shared/domain/value_objects/money.dart';

/// Credit sales and real collections of one period.
///
/// **Credit sales** are the unpaid part of the posted sales invoices dated in
/// the period: `invoice total - payments taken together with the sale`
/// (split payments at posting and counter payments, recognised by their
/// payment key `sale-<id>-pay-<n>` / `walk-in-sale-<id>`), never less than
/// zero per invoice. Payments recorded later are *collections*: they reduce
/// what is owed but do not change that the sale was on credit. Credit sales
/// are not cash received. Returns are not netted.
final class CreditPeriodFigures extends Equatable {
  /// Creates the figures.
  const CreditPeriodFigures({
    required this.salesTotal,
    required this.creditSales,
    required this.invoiceCount,
    required this.collections,
  });

  /// Total of the posted sales invoices dated in the period.
  final Money salesTotal;

  /// The part of them that was not paid at the sale.
  final Money creditSales;

  /// Posted invoices in the period.
  final int invoiceCount;

  /// Money actually received from customers in the period (payments minus
  /// refunds), whatever the invoice date.
  final Money collections;

  @override
  List<Object?> get props => [salesTotal, creditSales, invoiceCount, collections];
}
