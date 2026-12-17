import 'package:flutter_test/flutter_test.dart';
import 'package:inventrix/shared/domain/value_objects/invoice_template.dart';

void main() {
  group('InvoiceTemplate.parse', () {
    test('finds a template by its stored name', () {
      for (final template in InvoiceTemplate.values) {
        expect(InvoiceTemplate.parse(template.name), template);
      }
    });

    test('falls back to the standard template', () {
      expect(InvoiceTemplate.parse(null), InvoiceTemplate.standard);
      expect(InvoiceTemplate.parse('nonsense'), InvoiceTemplate.standard);
    });
  });
}
