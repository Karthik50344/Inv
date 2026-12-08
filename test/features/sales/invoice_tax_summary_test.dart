import 'package:flutter_test/flutter_test.dart';
import 'package:inventrix/features/sales/domain/entities/sales_invoice.dart';
import 'package:inventrix/features/sales/domain/services/invoice_layout.dart';
import 'package:inventrix/features/sales/domain/services/invoice_tax_summary.dart';
import 'package:inventrix/features/settings/domain/entities/business_profile.dart';
import 'package:inventrix/shared/domain/enums/document_status.dart';
import 'package:inventrix/shared/domain/value_objects/money.dart';

import '../../support/invoice_fixtures.dart';

void main() {
  group('InvoiceTaxSummary', () {
    test('intra-state: CGST + SGST add up to the invoice tax', () {
      final s = InvoiceTaxSummary.fromInvoice(
        invoice([
          line(
            1,
            1000000,
            1800,
            components: [
              comp('CGST', 'cgst', 900, 1000000, 90000),
              comp('SGST', 'sgst', 900, 1000000, 90000),
            ],
          ),
        ]),
      );
      expect(
        s.components.map(
          (r) => (r.name, r.rateBasisPoints, r.taxableMinor, r.amountMinor),
        ),
        [('CGST', 900, 1000000, 90000), ('SGST', 900, 1000000, 90000)],
      );
      expect(s.totalTax, inr(180000));
      expect(s.componentTotalMinor, 180000);
      expect(s.untrackedTaxMinor, 0);
      expect(s.effectiveRateBasisPoints, 1800);
      expect(s.reconciles, isTrue);
    });

    test('inter-state: only IGST, no CGST or SGST row', () {
      final s = InvoiceTaxSummary.fromInvoice(
        invoice([
          line(
            1,
            1000000,
            1800,
            components: [comp('IGST', 'igst', 1800, 1000000, 180000)],
          ),
        ]),
      );
      expect(s.components.single.name, 'IGST');
      expect(
        s.components.any((r) => r.name == 'CGST' || r.name == 'SGST'),
        isFalse,
      );
      expect(s.reconciles, isTrue);
    });

    test(
      'several rates in one invoice are separate rows summed across lines',
      () {
        final s = InvoiceTaxSummary.fromInvoice(
          invoice([
            line(
              1,
              10000,
              500,
              components: [
                comp('CGST', 'cgst', 250, 10000, 250),
                comp('SGST', 'sgst', 250, 10000, 250),
              ],
            ),
            line(
              2,
              20000,
              500,
              components: [
                comp('CGST', 'cgst', 250, 20000, 500),
                comp('SGST', 'sgst', 250, 20000, 500),
              ],
            ),
            line(
              3,
              10000,
              1800,
              components: [
                comp('CGST', 'cgst', 900, 10000, 900),
                comp('SGST', 'sgst', 900, 10000, 900),
              ],
            ),
          ]),
        );
        expect(s.components.length, 4);
        final cgst25 = s.components.firstWhere(
          (r) => r.name == 'CGST' && r.rateBasisPoints == 250,
        );
        expect(cgst25.taxableMinor, 30000); // two lines added up
        expect(cgst25.amountMinor, 750);
        expect(
          s.effectiveRateBasisPoints,
          isNull,
        ); // mixed rates: no single rate
        expect(s.totalTax, inr(750 * 2 + 900 * 2));
        expect(s.reconciles, isTrue);
      },
    );

    test('exempt and zero-rated lines are reported without tax rows', () {
      final s = InvoiceTaxSummary.fromInvoice(
        invoice([
          line(
            1,
            5000,
            0,
            snapshot: snap(const [], treatment: 'exempt'),
            components: const [],
          ),
          line(
            2,
            7000,
            0,
            snapshot: snap(const [], treatment: 'zero_rated'),
            components: const [],
          ),
          line(
            3,
            10000,
            1800,
            components: [comp('IGST', 'igst', 1800, 10000, 1800)],
          ),
        ]),
      );
      expect(s.taxFree.map((f) => (f.treatment, f.valueMinor)), [
        ('exempt', 5000),
        ('zero_rated', 7000),
      ]);
      expect(s.components.single.name, 'IGST');
      expect(s.taxableMinor, 10000);
      expect(s.reconciles, isTrue);
    });

    test('an old invoice without snapshots shows its stored tax', () {
      final s = InvoiceTaxSummary.fromInvoice(
        invoice([
          line(1, 10000, 1800, storedTax: 1800),
          line(2, 5000, 0, storedTax: 0),
        ]),
      );
      expect(s.hasComponents, isFalse);
      expect(s.untrackedTaxMinor, 1800);
      expect(s.totalTax, inr(1800));
      expect(s.reconciles, isTrue);
    });

    test('mixed old and new lines still reconcile exactly', () {
      final s = InvoiceTaxSummary.fromInvoice(
        invoice([
          line(1, 10000, 1800, storedTax: 1800),
          line(
            2,
            10000,
            1800,
            components: [comp('IGST', 'igst', 1800, 10000, 1800)],
          ),
        ]),
      );
      expect(s.componentTotalMinor, 1800);
      expect(s.untrackedTaxMinor, 1800);
      expect(s.totalTax, inr(3600));
      expect(s.reconciles, isTrue);
    });

    test('a rounding difference between a line and its components is kept as '
        'untracked tax, never lost', () {
      final s = InvoiceTaxSummary.fromInvoice(
        invoice([
          line(
            1,
            10000,
            500,
            storedTax: 501,
            components: [comp('GST', 'gst', 500, 10000, 500)],
          ),
        ]),
      );
      expect(s.untrackedTaxMinor, 1);
      expect(s.reconciles, isTrue);
    });

    test('reverse-charge tax is shown apart and is not in the invoice tax', () {
      final s = InvoiceTaxSummary.fromInvoice(
        invoice([
          line(
            1,
            10000,
            0,
            storedTax: 0,
            snapshot: snap(
              [comp('IGST', 'igst', 1800, 10000, 1800)],
              treatment: 'reverse_charge',
              reverseCharge: 1800,
            ),
          ),
        ]),
      );
      expect(s.reverseChargeMinor, 1800);
      expect(s.components, isEmpty);
      expect(s.totalTax, inr(0));
      expect(s.reconciles, isTrue);
    });

    test('inclusive pricing: taxable value excludes the tax', () {
      final s = InvoiceTaxSummary.fromInvoice(
        invoice([
          line(
            1,
            10000,
            1800,
            inclusive: true,
            components: [comp('IGST', 'igst', 1800, 10000, 1800)],
          ),
        ]),
      );
      expect(s.components.single.taxableMinor, 10000);
      expect(s.totalTax, inr(1800));
      expect(s.reconciles, isTrue);
    });

    test('fixed components have no rate and keep their own row', () {
      final s = InvoiceTaxSummary.fromInvoice(
        invoice([
          line(
            1,
            10000,
            0,
            components: [
              comp('Levy', 'custom', null, 10000, 500, method: 'fixed'),
            ],
          ),
        ]),
      );
      expect(s.components.single.rateBasisPoints, isNull);
      expect(s.components.single.method, 'fixed');
      expect(s.reconciles, isTrue);
    });
  });

  group('InvoiceLayout with the tax summary', () {
    InvoiceLayout layoutOf(
      SalesInvoice i, {
      InvoiceCustomerInfo? customer,
      InvoicePaymentInfo? payment,
    }) => InvoiceLayout.from(
      i,
      const BusinessProfile(name: 'Test Traders', taxId: '33ABCDE1234F1Z5'),
      money: money,
      date: date,
      customer: customer,
      payment: payment,
    );

    test('CGST + SGST table with the example of the specification', () {
      final l = layoutOf(
        invoice([
          line(
            1,
            1000000,
            1800,
            components: [
              comp('CGST', 'cgst', 900, 1000000, 90000),
              comp('SGST', 'sgst', 900, 1000000, 90000),
            ],
          ),
        ]),
      );
      expect(l.taxTable!.headers, ['Tax', 'Rate', 'Taxable value', 'Amount']);
      expect(l.taxTable!.rows, [
        ['CGST', '9%', 'INR 10000.00', 'INR 900.00'],
        ['SGST', '9%', 'INR 10000.00', 'INR 900.00'],
      ]);
      expect(l.taxTable!.totalRow, [
        'Total tax',
        '18%',
        'INR 10000.00',
        'INR 1800.00',
      ]);
      expect(l.grandTotal.value, 'INR 11800.00');
    });

    test('IGST only', () {
      final l = layoutOf(
        invoice([
          line(
            1,
            1000000,
            1800,
            components: [comp('IGST', 'igst', 1800, 1000000, 180000)],
          ),
        ]),
      );
      expect(l.taxTable!.rows, [
        ['IGST', '18%', 'INR 10000.00', 'INR 1800.00'],
      ]);
    });

    test('an old invoice prints one stored Tax row', () {
      final l = layoutOf(invoice([line(1, 10000, 1800, storedTax: 1800)]));
      expect(l.taxTable!.rows, [
        ['Tax', '', '', 'INR 18.00'],
      ]);
      expect(l.totals.map((t) => t.label), [
        'Subtotal',
        'Taxable amount',
        'Total tax',
      ]);
    });

    test('an invoice without any tax has no tax table', () {
      final l = layoutOf(invoice([line(1, 10000, 0, storedTax: 0)]));
      expect(l.taxTable, isNull);
      expect(l.totals.last.label, 'Tax');
    });

    test('exempt and reverse-charge notes', () {
      final l = layoutOf(
        invoice([
          line(
            1,
            5000,
            0,
            snapshot: snap(const [], treatment: 'exempt'),
            components: const [],
          ),
          line(
            2,
            10000,
            0,
            storedTax: 0,
            snapshot: snap(
              [comp('IGST', 'igst', 1800, 10000, 1800)],
              treatment: 'reverse_charge',
              reverseCharge: 1800,
            ),
          ),
        ]),
      );
      expect(l.taxNotes.first, startsWith('Exempt supplies: INR 50.00'));
      expect(l.taxNotes.last, contains('Reverse charge tax'));
      expect(l.taxNotes.last, contains('not included'));
    });

    test('customer GSTIN, business GSTIN and payment summary', () {
      final l = layoutOf(
        invoice([line(1, 10000, 0, storedTax: 0)]),
        customer: const InvoiceCustomerInfo(
          addressLines: ['12 Market Road', 'Chennai'],
          phone: '98',
          taxId: '29ABCDE1234F1Z5',
        ),
        payment: InvoicePaymentInfo(
          paid: inr(4000),
          outstanding: inr(6000),
          statusLabel: 'Partially paid',
        ),
      );
      expect(l.businessLines.last, 'GSTIN: 33ABCDE1234F1Z5');
      expect(
        l.meta.firstWhere((m) => m.label == 'GSTIN').value,
        '29ABCDE1234F1Z5',
      );
      expect(
        l.meta.firstWhere((m) => m.label == 'Address').value,
        '12 Market Road, Chennai',
      );
      expect(l.paymentLines.map((p) => (p.label, p.value)), [
        ('Amount paid', 'INR 40.00'),
        ('Outstanding', 'INR 60.00'),
        ('Payment status', 'Partially paid'),
      ]);
    });

    test(
      'a non-GST tax id is labelled Tax ID; the taxable column is present',
      () {
        expect(InvoiceLayout.taxIdLabel('GB123456789'), 'Tax ID');
        final l = layoutOf(invoice([line(1, 10000, 0, storedTax: 0)]));
        expect(l.columns, [
          '#',
          'Item',
          'Qty',
          'Rate',
          'Discount',
          'Taxable',
          'Tax',
          'Amount',
        ]);
        expect(l.rows.single.length, l.columns.length);
      },
    );

    test('inclusive invoices say so', () {
      final l = layoutOf(
        invoice([
          line(
            1,
            10000,
            1800,
            inclusive: true,
            components: [comp('IGST', 'igst', 1800, 10000, 1800)],
          ),
        ]),
      );
      expect(l.totals.first.label, 'Subtotal (incl. tax)');
      expect(l.rows.single[3], contains('(incl. tax)'));
    });

    test('rates are written without trailing zeros', () {
      expect(InvoiceLayout.percent(1800), '18%');
      expect(InvoiceLayout.percent(250), '2.5%');
      expect(InvoiceLayout.percent(5), '0.05%');
      expect(InvoiceLayout.percent(0), '0%');
    });
  });
}
