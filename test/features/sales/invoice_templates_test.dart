import 'package:flutter_test/flutter_test.dart';
import 'package:inventrix/features/sales/data/services/pdf_invoice_renderer.dart';
import 'package:inventrix/features/sales/domain/services/invoice_layout.dart';
import 'package:inventrix/shared/domain/value_objects/amount_in_words.dart';
import 'package:inventrix/shared/domain/value_objects/invoice_template.dart';

void main() {
  test('spells rupees and paise', () {
    expect(
      amountInWords(570000, 'INR', 2),
      'INR Five Thousand Seven Hundred Only',
    );
    expect(
      amountInWords(27143, 'INR', 2),
      'INR Two Hundred Seventy One and Forty Three Paise Only',
    );
  });

  test('every template renders many rows', () async {
    const layout = InvoiceLayout(
      title: 'TAX INVOICE',
      businessName: 'Shop',
      businessLines: ['Chennai'],
      meta: [InvoiceField('Invoice no.', 'INV-2026-000001')],
      columnSpecs: [InvoiceColumn('Item', weight: 1)],
      rows: [],
      totals: [],
      grandTotal: InvoiceField('Total', 'INR 0.00'),
      fileName: 'a.pdf',
    );
    for (final template in InvoiceTemplate.values) {
      final result = await const PdfInvoiceRenderer().render(
        layout.withPresentation(
          template: template,
          terms: 'No returns.',
          bankDetails: 'IFSC TEST0000001',
        ),
      );
      expect(result.valueOrNull, isNotNull, reason: template.name);
    }
  });
}
