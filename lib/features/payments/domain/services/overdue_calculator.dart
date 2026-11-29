import 'package:inventrix/features/payments/domain/entities/open_invoice.dart';
import 'package:inventrix/shared/domain/value_objects/money.dart';

/// The one definition of "overdue", shared by the credit card of a party and
/// the dashboard so their figures can never disagree.
///
/// An invoice is overdue when something is still outstanding on it and its
/// due date is before today (same UTC day rule as `PaymentStatusCalculator`).
/// The opening balance has no due date and is never overdue; advances that
/// were not allocated to the invoice are not netted against it.
abstract final class OverdueCalculator {
  /// Whether [invoice] has an outstanding amount and a due date before
  /// today.
  static bool isOverdue(OpenInvoice invoice, DateTime now) {
    final due = invoice.dueDate;
    return due != null &&
        invoice.outstanding.isPositive &&
        _day(due).isBefore(_day(now));
  }

  /// Sum of the outstanding amount of the overdue invoices. [like] only
  /// supplies the currency of the result.
  static Money overdue(
    Iterable<OpenInvoice> invoices,
    DateTime now,
    Money like,
  ) {
    var total = like - like;
    for (final invoice in invoices) {
      if (isOverdue(invoice, now)) {
        total += invoice.outstanding;
      }
    }
    return total;
  }

  static DateTime _day(DateTime value) {
    final utc = value.toUtc();
    return DateTime.utc(utc.year, utc.month, utc.day);
  }
}
