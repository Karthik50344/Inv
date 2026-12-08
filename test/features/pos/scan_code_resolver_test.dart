import 'package:flutter_test/flutter_test.dart';
import 'package:inventrix/features/pos/domain/services/scan_code_resolver.dart';

void main() {
  group('ScanCodeResolver barcodes', () {
    test('a plain barcode is looked up as read', () {
      final r = ScanCodeResolver.resolve(
        '8901234567890',
        format: ScanFormat.ean13,
      );
      expect(r.problem, isNull);
      expect(r.codes.first, '8901234567890');
    });

    test('UPC-A read as EAN-13 also tries the 12-digit form', () {
      final r = ScanCodeResolver.resolve(
        '0042100005264',
        format: ScanFormat.ean13,
      );
      expect(r.codes, contains('042100005264'));
    });

    test('UPC-A also tries the EAN-13 spelling', () {
      final r = ScanCodeResolver.resolve(
        '042100005264',
        format: ScanFormat.upcA,
      );
      expect(r.codes, contains('0042100005264'));
    });

    test('UPC-E expands to its UPC-A', () {
      expect(ScanCodeResolver.expandUpcE('04252614'), '042100005264');
      expect(ScanCodeResolver.expandUpcE('01234565'), '012345000065');
      final r = ScanCodeResolver.resolve('04252614', format: ScanFormat.upcE);
      expect(r.codes, contains('042100005264'));
    });

    test('EAN-8 that is not a UPC-E number system is not expanded', () {
      expect(ScanCodeResolver.expandUpcE('96385074'), isNull);
    });

    test('Code 128 text and SKUs are kept as they are', () {
      final r = ScanCodeResolver.resolve(
        '  p-000123 ',
        format: ScanFormat.code128,
      );
      expect(r.codes, ['p-000123']);
    });

    test('empty, binary and over-long input is refused', () {
      expect(ScanCodeResolver.resolve('   ').problem, ScanProblem.empty);
      expect(
        ScanCodeResolver.resolve('ab\u0000cd').problem,
        ScanProblem.unreadable,
      );
      expect(
        ScanCodeResolver.resolve('1' * 80, format: ScanFormat.code128).problem,
        ScanProblem.tooLong,
      );
    });
  });

  group('ScanCodeResolver QR codes', () {
    test('a QR that holds a plain code works like a barcode', () {
      final r = ScanCodeResolver.resolve('P-000001', format: ScanFormat.qr);
      expect(r.codes, ['P-000001']);
    });

    test('JSON payloads are searched for known keys only', () {
      final r = ScanCodeResolver.resolve(
        '{"name":"x","SKU":"P-000007","price":5}',
        format: ScanFormat.qr,
      );
      expect(r.codes.first, 'P-000007');
      final none = ScanCodeResolver.resolve(
        '{"wifi":"home","pass":"x"}',
        format: ScanFormat.qr,
      );
      expect(none.problem, ScanProblem.notAProductCode);
    });

    test('web addresses give their code parameter and are never opened', () {
      final r = ScanCodeResolver.resolve(
        'https://shop.example/p?barcode=8901234567890',
        format: ScanFormat.qr,
      );
      expect(r.codes.first, '8901234567890');
      final plain = ScanCodeResolver.resolve(
        'https://example.com/menu',
        format: ScanFormat.qr,
      );
      // A web address is never a product code and is never opened.
      expect(plain.problem, ScanProblem.notAProductCode);
    });

    test('inventrix product links and key:value forms are understood', () {
      expect(
        ScanCodeResolver.resolve(
          'inventrix://product/P-000009',
          format: ScanFormat.qr,
        ).codes.first,
        'P-000009',
      );
      expect(
        ScanCodeResolver.resolve('SKU: ABC-1', format: ScanFormat.qr).codes,
        contains('ABC-1'),
      );
      expect(
        ScanCodeResolver.resolve(
          'barcode=12345678',
          format: ScanFormat.qr,
        ).codes.first,
        '12345678',
      );
    });

    test('free text with spaces is not a product code', () {
      final r = ScanCodeResolver.resolve(
        'Hello there, scan me',
        format: ScanFormat.qr,
      );
      expect(r.problem, ScanProblem.notAProductCode);
      expect(r.codes, isEmpty);
    });

    test('a very long QR payload is refused', () {
      final r = ScanCodeResolver.resolve('x' * 600, format: ScanFormat.qr);
      expect(r.problem, ScanProblem.tooLong);
    });

    test('broken JSON does not throw', () {
      final r = ScanCodeResolver.resolve('{"sku": ', format: ScanFormat.qr);
      expect(r.problem, ScanProblem.notAProductCode);
    });
  });
}
