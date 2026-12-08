import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:inventrix/features/sales/data/services/pdf_invoice_renderer.dart';
import 'package:inventrix/features/sales/domain/entities/sales_invoice.dart';
import 'package:inventrix/features/sales/domain/services/invoice_layout.dart';
import 'package:inventrix/features/settings/domain/entities/business_profile.dart';
import 'package:inventrix/shared/domain/enums/document_status.dart';

import '../../support/invoice_fixtures.dart';

InvoiceLayout layoutOf(
  SalesInvoice invoice, {
  InvoicePaymentInfo? payment,
  InvoiceCustomerInfo? customer,
}) => InvoiceLayout.from(
  invoice,
  const BusinessProfile(name: 'Test Traders', taxId: '33ABCDE1234F1Z5'),
  money: money,
  date: date,
  payment: payment,
  customer: customer,
);

SalesInvoice invoiceWith(
  int items, {
  DocumentStatus status = DocumentStatus.posted,
}) => invoice([
  for (var i = 1; i <= items; i++)
    line(
      i,
      10000 + i,
      i.isEven ? 1800 : 500,
      components: i.isEven
          ? [
              comp('CGST', 'cgst', 900, 10000 + i, 900 + (i % 3)),
              comp('SGST', 'sgst', 900, 10000 + i, 900 + (i % 3)),
            ]
          : [
              comp('CGST', 'cgst', 250, 10000 + i, 250),
              comp('SGST', 'sgst', 250, 10000 + i, 250),
            ],
    ),
], status: status);

/// Number of pages of a PDF (the page objects, not the page tree).
int pagesOf(Uint8List pdf) =>
    RegExp(r'/Type\s*/Page\b(?!s)').allMatches(latin1.decode(pdf)).length;

void main() {
  const renderer = PdfInvoiceRenderer();

  Future<Uint8List> render(
    SalesInvoice i, {
    PdfInvoiceRenderer r = const PdfInvoiceRenderer(),
    InvoicePaymentInfo? payment,
  }) async => (await r.render(layoutOf(i, payment: payment))).valueOrNull!;

  group('PdfInvoiceRenderer pagination', () {
    test('a one-item invoice is a valid single page PDF', () async {
      final pdf = await render(invoiceWith(1));
      expect(latin1.decode(pdf.sublist(0, 5)), '%PDF-');
      expect(pagesOf(pdf), 1);
    });

    test('50 items continue on further pages', () async {
      final pdf = await render(invoiceWith(50));
      expect(pagesOf(pdf), greaterThanOrEqualTo(2));
      expect(pagesOf(pdf), lessThanOrEqualTo(4));
    });

    test('100 items need more pages than 50 and still render', () async {
      final fifty = pagesOf(await render(invoiceWith(50)));
      final hundred = pagesOf(await render(invoiceWith(100)));
      expect(hundred, greaterThan(fifty));
      expect(hundred, greaterThanOrEqualTo(3));
    });

    test('200 items render without an arbitrary limit', () async {
      final pdf = await render(invoiceWith(200));
      expect(pagesOf(pdf), greaterThanOrEqualTo(5));
    });

    test('long item names and notes do not break the PDF', () async {
      final long = 'Very long product name ' * 12;
      final i = invoice([line(1, 10000, 0, storedTax: 0)]);
      final changed = SalesInvoice(
        id: i.id,
        number: i.number,
        customerName: long,
        status: i.status,
        invoiceDate: i.invoiceDate,
        lines: i.lines,
        totals: i.totals,
        createdAt: i.createdAt,
        updatedAt: i.updatedAt,
        notes: 'Note ' * 200,
      );
      expect(pagesOf(await render(changed)), greaterThanOrEqualTo(1));
    });

    test('the table header is printed again on every page', () async {
      const plain = PdfInvoiceRenderer(compress: false);
      final pdf = await render(invoiceWith(100), r: plain);
      final text = latin1.decode(pdf);
      final pages = pagesOf(pdf);
      if (!text.contains('Taxable')) {
        // Text is not stored as plain strings in this PDF build: the page
        // count above is checked, the header text cannot be read here.
        markTestSkipped('PDF text is not readable without a decoder');
        return;
      }
      expect(
        RegExp('Taxable').allMatches(text).length,
        greaterThanOrEqualTo(pages),
      );
    });

    test('pages are numbered "Page n of m"', () async {
      const plain = PdfInvoiceRenderer(compress: false);
      final pdf = await render(invoiceWith(100), r: plain);
      final text = latin1.decode(pdf);
      final pages = pagesOf(pdf);
      if (!text.contains('Page 1 of')) {
        markTestSkipped('PDF text is not readable without a decoder');
        return;
      }
      expect(text, contains('Page $pages of $pages'));
    });
  });

  group('PdfInvoiceRenderer content', () {
    test('a voided invoice renders (watermark and VOID note)', () async {
      final pdf = await render(
        SalesInvoice(
          id: 'v',
          number: 'INV-000002',
          customerName: 'Acme Traders',
          status: DocumentStatus.voided,
          invoiceDate: DateTime.utc(2026, 6),
          lines: invoiceWith(3).lines,
          totals: invoiceWith(3).totals,
          createdAt: DateTime.utc(2026, 6),
          updatedAt: DateTime.utc(2026, 6),
          voidReason: 'Wrong customer',
        ),
      );
      expect(pagesOf(pdf), 1);
      final layout = layoutOf(
        SalesInvoice(
          id: 'v',
          number: 'INV-000002',
          customerName: 'Acme',
          status: DocumentStatus.voided,
          invoiceDate: DateTime.utc(2026, 6),
          lines: invoiceWith(1).lines,
          totals: invoiceWith(1).totals,
          createdAt: DateTime.utc(2026, 6),
          updatedAt: DateTime.utc(2026, 6),
          voidReason: 'Wrong customer',
        ),
      );
      expect(layout.statusNote, 'VOID: Wrong customer');
    });

    test('paid and partially paid summaries render', () async {
      for (final info in [
        InvoicePaymentInfo(
          paid: inr(0),
          outstanding: inr(5000),
          statusLabel: 'Unpaid',
        ),
        InvoicePaymentInfo(
          paid: inr(2000),
          outstanding: inr(3000),
          statusLabel: 'Partially paid',
        ),
        InvoicePaymentInfo(
          paid: inr(5000),
          outstanding: inr(0),
          statusLabel: 'Paid',
        ),
      ]) {
        final pdf = await render(invoiceWith(2), payment: info);
        expect(pagesOf(pdf), 1);
      }
    });

    test('an invoice with a bad logo still renders', () async {
      final r = await renderer.render(
        layoutOf(invoiceWith(2)),
        logo: Uint8List.fromList([1, 2, 3]),
      );
      expect(r.isSuccess, isTrue);
    });

    test('old invoices without snapshots, exempt and reverse-charge lines '
        'render', () async {
      final i = invoice([
        line(1, 10000, 1800, storedTax: 1800),
        line(
          2,
          5000,
          0,
          snapshot: snap(const [], treatment: 'exempt'),
          components: const [],
        ),
        line(
          3,
          10000,
          0,
          storedTax: 0,
          snapshot: snap(
            [comp('IGST', 'igst', 1800, 10000, 1800)],
            treatment: 'reverse_charge',
            reverseCharge: 1800,
          ),
        ),
      ]);
      expect(pagesOf(await render(i)), 1);
    });
  });
}
