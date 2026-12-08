import 'package:inventrix/features/customers/domain/entities/customer.dart';
import 'package:inventrix/features/pos/domain/entities/pos_settings.dart';
import 'package:inventrix/features/pos/domain/receipt/pos_sale_receipt.dart';
import 'package:inventrix/features/pos/domain/receipt/receipt_document.dart';
import 'package:inventrix/features/pos/domain/receipt/receipt_text.dart';
import 'package:inventrix/features/sales/domain/services/invoice_tax_summary.dart';
import 'package:inventrix/features/settings/domain/entities/business_profile.dart';
import 'package:inventrix/shared/domain/value_objects/money.dart';

/// Lays a sale out as a compact receipt for 58 mm or 80 mm paper.
///
/// Built only from the stored invoice, its immutable tax snapshots and the
/// payment facts; no tax or total is calculated again. Formatting of money
/// and dates is injected (kept out of the domain).
final class ReceiptComposer {
  /// Creates the composer. [formatMoney] gives a bare number (no symbol);
  /// [formatDateTime] gives local date and time.
  const ReceiptComposer({
    required String Function(Money) formatMoney,
    required String Function(DateTime) formatDateTime,
  }) : _money = formatMoney,
       _dateTime = formatDateTime;

  final String Function(Money) _money;
  final String Function(DateTime) _dateTime;

  String _m(Money value) => ReceiptText.ascii(_money(value));

  /// Composes the receipt of [sale].
  ReceiptDocument compose(
    PosSaleReceipt sale, {
    required BusinessProfile business,
    required PosSettings settings,
  }) {
    final width = settings.receiptWidth;
    final cols = width.columns;
    final invoice = sale.invoice;
    final lines = <ReceiptLine>[];
    void text(String value, {bool bold = false}) {
      for (final part in ReceiptText.wrap(ReceiptText.ascii(value), cols)) {
        lines.add(ReceiptLine(part, bold: bold));
      }
    }

    void centered(String value, {bool bold = false}) {
      for (final part in ReceiptText.wrap(ReceiptText.ascii(value), cols)) {
        lines.add(ReceiptLine(ReceiptText.centered(part, cols), bold: bold));
      }
    }

    void pair(String l, String r, {bool bold = false}) => lines.add(
      ReceiptLine(ReceiptText.pair(ReceiptText.ascii(l), r, cols), bold: bold),
    );
    void rule([String c = '-']) =>
        lines.add(ReceiptLine(ReceiptText.rule(cols, char: c)));

    // Header.
    final name = ReceiptText.ascii(business.name).trim();
    if (name.length <= cols ~/ 2) {
      lines.add(
        ReceiptLine(
          ReceiptText.centered(name, cols ~/ 2),
          bold: true,
          large: true,
        ),
      );
    } else {
      centered(name, bold: true);
    }
    if (settings.showBusinessAddress) {
      final address = business.address?.trim() ?? '';
      if (address.isNotEmpty) {
        centered(address);
      }
      final place = business.locationLine;
      if (place != null) {
        centered(place);
      }
    }
    final phone = business.phone?.trim() ?? '';
    if (settings.showBusinessPhone && phone.isNotEmpty) {
      centered('Ph: $phone');
    }
    final taxId = business.taxId?.trim() ?? '';
    if (settings.showTaxId && taxId.isNotEmpty) {
      final label = invoice.totals.total.currencyCode == 'INR'
          ? 'GSTIN'
          : 'Tax ID';
      centered('$label: $taxId');
    }
    rule();

    // Meta.
    text('Receipt: ${invoice.displayNumber}');
    text('Date: ${_dateTime(invoice.postedAt ?? invoice.invoiceDate)}');
    final cashier = settings.cashierName.trim();
    if (cashier.isNotEmpty) {
      text('Cashier: $cashier');
    }
    if (invoice.customerId != null && invoice.customerId != Customer.walkInId) {
      text('Customer: ${invoice.customerName}');
    }
    rule();

    // Items.
    for (final line in invoice.lines) {
      text(line.productName);
      final detail =
          '  ${line.quantity.toDecimalString()} ${line.unitSymbol} x '
          '${_m(line.unitPrice)}';
      pair(detail, _m(line.total));
      if (line.discountAmount.isPositive) {
        pair('  Discount', '-${_m(line.discountAmount)}');
      }
    }
    rule();

    // Totals and tax summary.
    final totals = invoice.totals;
    pair('Subtotal', _m(totals.gross));
    if (totals.discount.isPositive) {
      pair('Discount', '-${_m(totals.discount)}');
    }
    pair('Taxable amount', _m(totals.net));
    final summary = InvoiceTaxSummary.fromInvoice(invoice);
    for (final row in summary.components) {
      final rate = row.rateBasisPoints;
      final label = rate == null ? row.name : '${row.name} ${_rate(rate)}%';
      pair(
        label,
        _m(
          Money.fromMinor(
            row.amountMinor,
            currencyCode: totals.tax.currencyCode,
            decimalPlaces: totals.tax.decimalPlaces,
          ),
        ),
      );
    }
    if (summary.untrackedTaxMinor != 0) {
      pair(
        'Tax',
        _m(
          Money.fromMinor(
            summary.untrackedTaxMinor,
            currencyCode: totals.tax.currencyCode,
            decimalPlaces: totals.tax.decimalPlaces,
          ),
        ),
      );
    }
    pair('Total tax', _m(totals.tax));
    rule('=');
    final grand = '${totals.total.currencyCode} ${_m(totals.total)}';
    final half = cols ~/ 2;
    lines.add(
      ReceiptLine(
        ReceiptText.pair('TOTAL', grand, half),
        bold: true,
        large: true,
      ),
    );
    rule('=');

    // Payment.
    for (final payment in sale.payments) {
      pair(payment.methodName, _m(payment.received));
    }
    if (sale.payments.isNotEmpty) {
      pair('Amount received', _m(sale.tendered), bold: true);
    }
    if (sale.change.isPositive) {
      pair('Change due', _m(sale.change), bold: true);
    }
    if (sale.balanceDue.isPositive) {
      pair('Balance due', _m(sale.balanceDue), bold: true);
    }

    // Footer.
    final footer = settings.receiptFooter.trim();
    if (footer.isNotEmpty) {
      lines.add(ReceiptLine.blank);
      centered(footer);
    }
    return ReceiptDocument(
      width: width,
      lines: List.unmodifiable(lines),
      title: invoice.displayNumber,
    );
  }

  /// A short page to check the printer, paper width and connection.
  ReceiptDocument testPage({
    required ReceiptWidth width,
    required String printerName,
    required DateTime now,
  }) {
    final cols = width.columns;
    final lines = <ReceiptLine>[
      ReceiptLine(
        ReceiptText.centered('TEST PRINT', cols ~/ 2),
        bold: true,
        large: true,
      ),
      ReceiptLine(ReceiptText.rule(cols)),
      for (final part in ReceiptText.wrap(
        ReceiptText.ascii('Printer: $printerName'),
        cols,
      ))
        ReceiptLine(part),
      ReceiptLine('Paper: ${width.label} ($cols columns)'),
      ReceiptLine(ReceiptText.ascii(_dateTime(now))),
      ReceiptLine(ReceiptText.rule(cols)),
      ReceiptLine(
        '1234567890' * (cols ~/ 10) + '12345678901'.substring(0, cols % 10),
      ),
      ReceiptLine(ReceiptText.centered('If you can read this,', cols)),
      ReceiptLine(ReceiptText.centered('the printer is ready.', cols)),
    ];
    return ReceiptDocument(width: width, lines: lines, title: 'test-print');
  }

  String _rate(int basisPoints) {
    final whole = basisPoints ~/ 100;
    final frac = basisPoints % 100;
    if (frac == 0) {
      return '$whole';
    }
    final digits = frac
        .toString()
        .padLeft(2, '0')
        .replaceFirst(RegExp(r'0$'), '');
    return '$whole.$digits';
  }
}
