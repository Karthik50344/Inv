import 'package:flutter_test/flutter_test.dart';
import 'package:inventrix/features/pos/domain/services/scan_code_resolver.dart';
import 'package:inventrix/features/pos/domain/usecases/lookup_scanned_product.dart';
import 'package:inventrix/features/products/domain/usecases/assign_product_barcode.dart';

import '../../support/pos_fixture.dart';

void main() {
  late PosFixture f;
  setUp(() => f = PosFixture());

  group('LookupScannedProduct', () {
    test('finds a product by its barcode', () async {
      final soap = await f.addPosProduct(barcode: '8901234567890');
      final r = await f.lookup('8901234567890', format: ScanFormat.ean13);
      final found = r.valueOrNull as ScanFound;
      expect(found.product.id, soap.id);
      expect(found.available.toDecimalString(), '10');
    });

    test('finds a product by its SKU, in any case', () async {
      final soap = await f.addPosProduct(sku: 'SOAP-1');
      final r = await f.lookup('soap-1');
      expect((r.valueOrNull as ScanFound).product.id, soap.id);
    });

    test('a barcode match wins over a SKU match', () async {
      final bySku = await f.addPosProduct(name: 'A', sku: 'ABCD1234');
      final byBarcode = await f.addPosProduct(name: 'B', barcode: 'ABCD1234');
      final r = await f.lookup('ABCD1234');
      expect((r.valueOrNull as ScanFound).product.id, byBarcode.id);
      expect(bySku.id, isNot(byBarcode.id));
    });

    test('QR codes holding a SKU or JSON resolve to the product', () async {
      final soap = await f.addPosProduct(sku: 'P-000042');
      for (final qr in [
        'P-000042',
        '{"sku":"P-000042"}',
        'https://x.test/p?sku=P-000042',
      ]) {
        final r = await f.lookup(qr, format: ScanFormat.qr);
        expect((r.valueOrNull as ScanFound).product.id, soap.id, reason: qr);
      }
    });

    test('UPC-A scanned as EAN-13 still finds the product', () async {
      final soap = await f.addPosProduct(barcode: '042100005264');
      final r = await f.lookup('0042100005264', format: ScanFormat.ean13);
      expect((r.valueOrNull as ScanFound).product.id, soap.id);
    });

    test('an unknown barcode is reported with the code', () async {
      await f.addPosProduct(barcode: '11112222');
      final r = await f.lookup('99998888');
      expect(r.valueOrNull, const ScanNotFound('99998888'));
    });

    test('a QR code that is not a product code is handled safely', () async {
      final r = await f.lookup(
        'https://example.com/menu',
        format: ScanFormat.qr,
      );
      expect(r.valueOrNull, isA<ScanNotAProductCode>());
    });

    test('an archived product is reported, not added', () async {
      final soap = await f.addPosProduct(barcode: '12345678');
      f.products.items[soap.id] = soap.archived(f.clock.now());
      final r = await f.lookup('12345678');
      expect(r.valueOrNull, isA<ScanProductArchived>());
    });

    test('a product without stock is reported out of stock', () async {
      await f.addPosProduct(barcode: '12345678', stock: '0');
      final r = await f.lookup('12345678');
      expect(r.valueOrNull, isA<ScanOutOfStock>());
    });
  });

  group('AssignProductBarcode', () {
    late AssignProductBarcode assign;
    setUp(() {
      assign = AssignProductBarcode(
        products: f.products,
        audit: f.audit,
        transactions: f.posTx,
        ids: f.ids,
        clock: f.clock,
      );
    });

    test(
      'gives a product without a barcode its barcode, nothing else changes',
      () async {
        final soap = await f.addPosProduct(selling: '50');
        final r = await assign(soap.id, ' 8901234567890 ');
        final updated = r.valueOrNull!;
        expect(updated.barcode, '8901234567890');
        expect(updated.sku, soap.sku);
        expect(updated.sellingPrice, soap.sellingPrice);
        expect(updated.name, soap.name);
        expect(f.audit.entries.last.action, 'updated');
      },
    );

    test('never silently shares a barcode between two products', () async {
      await f.addPosProduct(name: 'A', barcode: '11112222');
      final b = await f.addPosProduct(name: 'B');
      final r = await assign(b.id, '11112222');
      expect(r.isFailure, isTrue);
      expect(f.products.items[b.id]!.barcode, isNull);
    });

    test('rejects bad formats and unknown products', () async {
      final soap = await f.addPosProduct();
      expect((await assign(soap.id, 'ab')).isFailure, isTrue);
      expect((await assign(soap.id, 'bad code!')).isFailure, isTrue);
      expect((await assign('nope', '12345678')).isFailure, isTrue);
    });

    test('assigning the same barcode again changes nothing', () async {
      final soap = await f.addPosProduct(barcode: '12345678');
      final before = f.audit.entries.length;
      expect((await assign(soap.id, '12345678')).isSuccess, isTrue);
      expect(f.audit.entries.length, before);
    });
  });
}
