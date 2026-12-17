import 'package:equatable/equatable.dart';
import 'package:inventrix/features/sales/domain/entities/sales_invoice.dart';
import 'package:inventrix/features/sales/domain/entities/sales_line.dart';
import 'package:inventrix/features/sales/domain/services/invoice_tax_summary.dart';
import 'package:inventrix/features/settings/domain/entities/business_profile.dart';
import 'package:inventrix/shared/domain/enums/document_status.dart';
import 'package:inventrix/shared/domain/value_objects/amount_in_words.dart';
import 'package:inventrix/shared/domain/value_objects/invoice_template.dart';
import 'package:inventrix/shared/domain/value_objects/money.dart';

/// A label / value pair of an invoice (a meta line or a total).
final class InvoiceField extends Equatable {
  /// Creates a field.
  const InvoiceField(this.label, this.value);

  /// What the value is.
  final String label;

  /// The printed value.
  final String value;

  @override
  List<Object?> get props => [label, value];
}

/// How one column of the item table is printed.
final class InvoiceColumn extends Equatable {
  /// Creates a column.
  const InvoiceColumn(
    this.label, {
    required this.weight,
    this.alignRight = true,
    this.fixedWidth,
  });

  /// Header text.
  final String label;

  /// Relative width (ignored when [fixedWidth] is set).
  final double weight;

  /// Numbers are right aligned, text is left aligned.
  final bool alignRight;

  /// Width in points, for narrow columns such as the line number.
  final double? fixedWidth;

  @override
  List<Object?> get props => [label, weight, alignRight, fixedWidth];
}

/// The component-wise tax table of an invoice.
final class InvoiceTaxTable extends Equatable {
  /// Creates the table.
  const InvoiceTaxTable({
    required this.headers,
    required this.rows,
    required this.totalRow,
  });

  /// Column headers.
  final List<String> headers;

  /// One row per component and rate (plus untracked tax of old invoices).
  final List<List<String>> rows;

  /// The "Total tax" row.
  final List<String> totalRow;

  @override
  List<Object?> get props => [headers, rows, totalRow];
}

/// Customer details printed on the invoice. They come from the customer
/// record as it is today: the invoice itself only stores the name.
final class InvoiceCustomerInfo extends Equatable {
  /// Creates the details.
  const InvoiceCustomerInfo({
    this.addressLines = const [],
    this.phone,
    this.taxId,
  });

  /// Address lines.
  final List<String> addressLines;

  /// Phone number.
  final String? phone;

  /// Tax id (GSTIN).
  final String? taxId;

  @override
  List<Object?> get props => [addressLines, phone, taxId];
}

/// Payment position printed after the totals.
final class InvoicePaymentInfo extends Equatable {
  /// Creates the position.
  const InvoicePaymentInfo({
    required this.paid,
    required this.outstanding,
    this.statusLabel,
  });

  /// Money received for the invoice (net of refunds).
  final Money paid;

  /// What is still to be paid.
  final Money outstanding;

  /// Payment status text (Paid, Partially paid, Unpaid, Overdue...).
  final String? statusLabel;

  @override
  List<Object?> get props => [paid, outstanding, statusLabel];
}

/// Everything a printed invoice shows, as plain text, so the PDF renderer
/// only has to draw it. Built from the stored invoice and its immutable tax
/// snapshots; nothing is recalculated.
final class InvoiceLayout extends Equatable {
  /// Creates a layout.
  const InvoiceLayout({
    required this.title,
    required this.businessName,
    required this.businessLines,
    required this.meta,
    required this.columnSpecs,
    required this.rows,
    required this.totals,
    required this.grandTotal,
    required this.fileName,
    this.taxTable,
    this.taxNotes = const [],
    this.paymentLines = const [],
    this.invoiceNumber = '',
    this.statusNote,
    this.notes,
    this.template = InvoiceTemplate.standard,
    this.terms = '',
    this.bankDetails = '',
    this.totalInWords = '',
    this.taxInWords = '',
  });

  /// Builds the layout of [invoice].
  ///
  /// [customer] and [payment] are optional: without them the layout is the
  /// stored invoice only (as for the auditor package).
  factory InvoiceLayout.from(
    SalesInvoice invoice,
    BusinessProfile business, {
    required String Function(Money) money,
    required String Function(DateTime) date,
    InvoiceCustomerInfo? customer,
    InvoicePaymentInfo? payment,
  }) {
    // The classification column appears only when some line has a code, so
    // invoices of products without one print without it.
    final hasClassification = invoice.lines.any(
      (l) => l.classification != null,
    );
    final onlyHsnSac = invoice.lines
        .where((l) => l.classification != null)
        .every(
          (l) =>
              l.classification!.system == 'hsn' ||
              l.classification!.system == 'sac',
        );
    String classificationCell(SalesLine line) {
      final c = line.classification;
      if (c == null) {
        return '-';
      }
      return onlyHsnSac ? c.code : c.label;
    }

    final columns = <InvoiceColumn>[
      const InvoiceColumn('#', weight: 0, alignRight: false, fixedWidth: 20),
      const InvoiceColumn('Item', weight: 3.2, alignRight: false),
      if (hasClassification)
        InvoiceColumn(
          onlyHsnSac ? 'HSN/SAC' : 'Code',
          weight: 1.3,
          alignRight: false,
        ),
      const InvoiceColumn('Qty', weight: 1.2),
      const InvoiceColumn('Rate', weight: 1.6),
      const InvoiceColumn('Discount', weight: 1.3),
      const InvoiceColumn('Taxable', weight: 1.6),
      const InvoiceColumn('Tax', weight: 1.9),
      const InvoiceColumn('Amount', weight: 1.7),
    ];
    final rows = <List<String>>[
      for (final line in invoice.lines)
        [
          '${line.lineNo}',
          if (line.sku.isEmpty)
            line.productName
          else
            '${line.productName}\n${line.sku}',
          if (hasClassification) classificationCell(line),
          '${line.quantity.toDecimalString()} ${line.unitSymbol}',
          if (line.priceIncludesTax)
            '${money(line.unitPrice)} (incl. tax)'
          else
            money(line.unitPrice),
          if (line.discountAmount.isPositive) money(line.discountAmount) else '-',
          money(line.net),
          _lineTaxCell(line, money),
          money(line.total),
        ],
    ];

    final summary = InvoiceTaxSummary.fromInvoice(invoice);
    final tax = invoice.totals.tax;
    Money minor(int value) => Money.fromMinor(
      value,
      currencyCode: tax.currencyCode,
      decimalPlaces: tax.decimalPlaces,
    );
    final allInclusive =
        invoice.lines.isNotEmpty && invoice.lines.every((l) => l.priceIncludesTax);
    final showTaxTable = summary.hasComponents ||
        summary.untrackedTaxMinor != 0 ||
        summary.taxFree.isNotEmpty;
    final taxTable = showTaxTable
        ? InvoiceTaxTable(
            headers: const ['Tax', 'Rate', 'Taxable value', 'Amount'],
            rows: [
              for (final r in summary.components)
                [
                  r.name,
                  r.rateBasisPoints == null
                      ? 'Fixed'
                      : percent(r.rateBasisPoints!),
                  money(minor(r.taxableMinor)),
                  money(minor(r.amountMinor)),
                ],
              if (summary.untrackedTaxMinor != 0)
                ['Tax', '', '', money(minor(summary.untrackedTaxMinor))],
            ],
            totalRow: [
              'Total tax',
              summary.effectiveRateBasisPoints == null
                  ? ''
                  : percent(summary.effectiveRateBasisPoints!),
              money(minor(summary.taxableMinor)),
              money(tax),
            ],
          )
        : null;
    final taxNotes = <String>[
      for (final f in summary.taxFree)
        '${f.label}: ${money(minor(f.valueMinor))} '
            '(${f.lineCount} ${f.lineCount == 1 ? 'item' : 'items'})',
      if (summary.reverseChargeMinor > 0)
        'Reverse charge tax (payable by the buyer, not included in the '
            'total): ${money(minor(summary.reverseChargeMinor))}',
    ];

    final number = invoice.number;
    final status = invoice.status;
    final due = invoice.dueDate;
    final reference = invoice.customerReference;
    final voidReason = invoice.voidReason;
    final taxId = business.taxId;
    final customerAddress = customer?.addressLines ?? const <String>[];
    final customerPhone = customer?.phone;
    final customerTaxId = customer?.taxId;
    return InvoiceLayout(
      title: status == DocumentStatus.posted || status == DocumentStatus.voided
          ? 'TAX INVOICE'
          : 'DRAFT INVOICE',
      invoiceNumber: number ?? 'Draft',
      businessName: business.name,
      businessLines: [
        if (business.address != null) ...business.address!.split('\n'),
        if (business.locationLine != null) business.locationLine!,
        if (business.phone != null) 'Phone: ${business.phone}',
        if (business.email != null) 'Email: ${business.email}',
        if (taxId != null) '${taxIdLabel(taxId)}: $taxId',
      ],
      meta: [
        InvoiceField('Invoice no.', number ?? 'Draft'),
        InvoiceField('Date', date(invoice.invoiceDate)),
        if (due != null) InvoiceField('Due date', date(due)),
        InvoiceField('Bill to', invoice.customerName),
        if (customerAddress.isNotEmpty)
          InvoiceField('Address', customerAddress.join(', ')),
        if (customerPhone != null) InvoiceField('Phone', customerPhone),
        if (customerTaxId != null)
          InvoiceField(taxIdLabel(customerTaxId), customerTaxId),
        if (reference != null) InvoiceField('Reference', reference),
      ],
      columnSpecs: columns,
      rows: rows,
      taxTable: taxTable,
      taxNotes: taxNotes,
      totals: [
        InvoiceField(
          allInclusive ? 'Subtotal (incl. tax)' : 'Subtotal',
          money(invoice.totals.gross),
        ),
        if (invoice.totals.discount.isPositive)
          InvoiceField('Discount', '- ${money(invoice.totals.discount)}'),
        InvoiceField('Taxable amount', money(invoice.totals.net)),
        InvoiceField(showTaxTable ? 'Total tax' : 'Tax', money(tax)),
      ],
      grandTotal: InvoiceField('Total', money(invoice.totals.total)),
      paymentLines: [
        if (payment != null) ...[
          InvoiceField('Amount paid', money(payment.paid)),
          InvoiceField('Outstanding', money(payment.outstanding)),
          if (payment.statusLabel != null)
            InvoiceField('Payment status', payment.statusLabel!),
        ],
      ],
      statusNote: status == DocumentStatus.voided
          ? 'VOID${voidReason == null ? '' : ': $voidReason'}'
          : null,
      notes: invoice.notes,
      totalInWords: amountInWords(
        invoice.totals.total.minorUnits,
        tax.currencyCode,
        tax.decimalPlaces,
      ),
      taxInWords: amountInWords(
        tax.minorUnits,
        tax.currencyCode,
        tax.decimalPlaces,
      ),
      fileName: _fileName(invoice),
    );
  }

  /// `18%`, `2.5%`: a rate in basis points without trailing zeros.
  /// The same invoice with the chosen look and footer text.
  InvoiceLayout withPresentation({
    required InvoiceTemplate template,
    required String terms,
    required String bankDetails,
  }) => InvoiceLayout(
    title: title,
    businessName: businessName,
    businessLines: businessLines,
    meta: meta,
    columnSpecs: columnSpecs,
    rows: rows,
    totals: totals,
    grandTotal: grandTotal,
    fileName: fileName,
    taxTable: taxTable,
    taxNotes: taxNotes,
    paymentLines: paymentLines,
    invoiceNumber: invoiceNumber,
    statusNote: statusNote,
    notes: notes,
    totalInWords: totalInWords,
    taxInWords: taxInWords,
    template: template,
    terms: terms,
    bankDetails: bankDetails,
  );

  static String percent(int bp) {
    final whole = bp ~/ 100;
    final fraction = bp % 100;
    if (fraction == 0) {
      return '$whole%';
    }
    final text = fraction.toString().padLeft(2, '0').replaceAll(RegExp(r'0+$'), '');
    return '$whole.$text%';
  }

  /// "GSTIN" for a 15-character GST number, otherwise "Tax ID".
  static String taxIdLabel(String id) =>
      RegExp(r'^\d{2}[A-Z]{5}\d{4}[A-Z][A-Z\d]Z[A-Z\d]$').hasMatch(id.trim().toUpperCase())
      ? 'GSTIN'
      : 'Tax ID';

  static String _lineTaxCell(SalesLine line, String Function(Money) money) {
    if (line.taxRateBp == 0 && !line.tax.isPositive) {
      return '-';
    }
    if (line.taxRateBp == 0) {
      return money(line.tax); // a fixed amount
    }
    return '${percent(line.taxRateBp)} ${money(line.tax)}';
  }

  static String _fileName(SalesInvoice invoice) {
    final base = (invoice.number ?? 'draft-${invoice.id}').replaceAll(
      RegExp('[^A-Za-z0-9_-]'),
      '_',
    );
    return '$base.pdf';
  }

  /// Document title (TAX INVOICE / DRAFT INVOICE).
  final String title;

  /// Invoice number, repeated in the running header of later pages.
  final String invoiceNumber;

  /// Business name.
  final String businessName;

  /// Business address, contact and tax id lines.
  final List<String> businessLines;

  /// Invoice and customer details.
  final List<InvoiceField> meta;

  /// How the item table is laid out.
  final List<InvoiceColumn> columnSpecs;

  /// Column headers of the item table.
  List<String> get columns => [for (final c in columnSpecs) c.label];

  /// One text row per invoice line.
  final List<List<String>> rows;

  /// Component-wise tax table, when there is anything to show.
  final InvoiceTaxTable? taxTable;

  /// Exempt / zero-rated / reverse-charge notes.
  final List<String> taxNotes;

  /// Subtotal, discount, taxable amount and tax.
  final List<InvoiceField> totals;

  /// The invoice total.
  final InvoiceField grandTotal;

  /// Paid / outstanding / status, when known.
  final List<InvoiceField> paymentLines;

  /// "VOID: reason" for a voided invoice.
  final String? statusNote;

  /// Free notes.
  final String? notes;

  /// Suggested file name.
  final String fileName;

  final InvoiceTemplate template;

  final String terms;

  final String bankDetails;

  final String totalInWords;

  final String taxInWords;

  @override
  List<Object?> get props => [
    title,
    invoiceNumber,
    businessName,
    businessLines,
    meta,
    columnSpecs,
    rows,
    taxTable,
    taxNotes,
    totals,
    grandTotal,
    paymentLines,
    statusNote,
    notes,
    fileName,
    template,
    terms,
    bankDetails,
    totalInWords,
    taxInWords,
  ];
}
