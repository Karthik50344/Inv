import 'package:flutter_test/flutter_test.dart';
import 'package:inventrix/core/errors/failure.dart';
import 'package:inventrix/core/result/result.dart';
import 'package:inventrix/features/settings/domain/entities/numbering_settings.dart';
import 'package:inventrix/features/settings/domain/repositories/numbering_repository.dart';
import 'package:inventrix/shared/domain/services/document_kind.dart';
import 'package:inventrix/features/customers/domain/usecases/ensure_walk_in_customer.dart';
import 'package:inventrix/features/inventory/domain/usecases/adjust_stock.dart';
import 'package:inventrix/features/pos/domain/entities/pos_settings.dart';
import 'package:inventrix/features/products/domain/usecases/assign_product_barcode.dart';
import 'package:inventrix/features/pos/domain/receipt/receipt_composer.dart';
import 'package:inventrix/features/pos/domain/services/scan_code_resolver.dart';
import 'package:inventrix/features/pos/domain/usecases/pos_receipt_service.dart';
import 'package:inventrix/features/pos/presentation/bloc/pos_cart_cubit.dart';
import 'package:inventrix/features/pos/presentation/bloc/pos_checkout_cubit.dart';
import 'package:inventrix/shared/domain/value_objects/money.dart';

import '../../support/fakes.dart';
import '../../support/pos_fixture.dart';
import '../../support/sales_fakes.dart';

class FakeNumbering implements NumberingRepository {
  @override
  Future<Result<NumberingSettings>> load() async =>
      const Result.success(NumberingSettings());
  @override
  Future<Result<void>> save(NumberingSettings settings) async =>
      const Result.success(null);
  @override
  Future<Result<void>> advanceTo(DocumentKind kind, int nextNumber) async =>
      const Result.success(null);
}

String bare(Money m) => m.toPlainString();
String when(DateTime d) => 'now';

void main() {
  late PosFixture f;
  late FakePosSettingsRepository posSettings;
  late PosCartCubit cart;
  late PosCheckoutCubit checkout;
  late FakeThermalTransport thermal;
  late FakePosReceiptRepository store;

  setUp(() async {
    f = PosFixture();
    posSettings = FakePosSettingsRepository();
    thermal = FakeThermalTransport();
    store = FakePosReceiptRepository();
    cart = PosCartCubit(
      lookup: f.lookup,
      assignBarcode: AssignProductBarcode(
        products: f.products,
        audit: f.audit,
        transactions: f.posTx,
        ids: f.ids,
        clock: f.clock,
      ),
      builder: f.lineBuilder,
      stockCheck: f.stockCheck,
      products: f.products,
      customers: f.customers,
      ensureWalkIn: EnsureWalkInCustomer(
        customers: f.customers,
        settings: f.settings,
        clock: f.clock,
      ),
      settings: f.settings,
      numbering: FakeNumbering(),
      posSettings: posSettings,
      drafts: store,
      clock: f.clock,
    );
    checkout = PosCheckoutCubit(
      post: f.postPos,
      methods: f.methods,
      walkInPolicy: f.walkIn,
      settings: f.settings,
      posSettings: posSettings,
      receipts: PosReceiptService(
        settings: f.settings,
        posSettings: posSettings,
        composer: const ReceiptComposer(
          formatMoney: bare,
          formatDateTime: when,
        ),
        pdf: FakeReceiptPdf(),
        sharer: FakeInvoiceFileSharer(),
        thermal: thermal,
        system: FakeSystemPrint(),
        sales: f.sales,
        store: store,
        clock: f.clock,
      ),
    );
  });
  tearDown(() async {
    await cart.close();
    await checkout.close();
  });

  Future<void> ready() async {
    await cart.load();
    expect(cart.state.status.name, 'loaded');
  }

  Future<void> scan(String code, {ScanFormat format = ScanFormat.ean13}) async {
    f.clock.advance(const Duration(seconds: 3));
    await cart.onScan(code, format);
  }

  Future<void> openFor(int minor) async {
    await checkout.open(
      total: Money.fromMinor(minor, currencyCode: 'INR', decimalPlaces: 2),
      registeredCustomer: false,
    );
  }

  group('cart', () {
    test('scanning a barcode adds the product with quantity 1', () async {
      final soap = await f.addPosProduct(
        barcode: '8901234567890',
        selling: '50',
      );
      await ready();
      await scan('8901234567890');
      expect(cart.state.lines.length, 1);
      expect(cart.state.lines.single.key, soap.id);
      expect(cart.state.lines.single.input.quantity, '1');
      expect(cart.state.totals!.total.minorUnits, 5000);
      expect(cart.state.notice!.kind, PosNoticeKind.added);
      expect(cart.state.recent.single.id, soap.id);
    });

    test('scanning the same product again raises the quantity', () async {
      await f.addPosProduct(barcode: '8901234567890', selling: '50');
      await ready();
      await scan('8901234567890');
      await scan('8901234567890');
      await scan('8901234567890');
      expect(cart.state.lines.length, 1);
      expect(cart.state.lines.single.input.quantity, '3');
      expect(cart.state.totals!.total.minorUnits, 15000);
    });

    test('duplicate camera callbacks for one scan add one item', () async {
      await f.addPosProduct(barcode: '8901234567890');
      await ready();
      // 20 callbacks within one second (the same clock instant).
      for (var i = 0; i < 20; i++) {
        await cart.onScan('8901234567890', ScanFormat.ean13);
      }
      expect(cart.state.lines.single.input.quantity, '1');
    });

    test('a typed code is never swallowed by the duplicate guard', () async {
      await f.addPosProduct(barcode: '8901234567890');
      await ready();
      await cart.submitCode('8901234567890');
      await cart.submitCode('8901234567890');
      expect(cart.state.lines.single.input.quantity, '2');
    });

    test('a QR code with a SKU adds the product', () async {
      await f.addPosProduct(sku: 'P-000042');
      await ready();
      await scan('{"sku":"P-000042"}', format: ScanFormat.qr);
      expect(cart.state.lines.length, 1);
    });

    test(
      'an unknown barcode gives a message and offers to assign it',
      () async {
        await ready();
        await scan('55556666');
        expect(cart.state.lines, isEmpty);
        expect(cart.state.notice!.kind, PosNoticeKind.problem);
        expect(cart.state.notice!.unknownCode, '55556666');
      },
    );

    test('an unsupported QR code is reported without a code offer', () async {
      await ready();
      await scan('https://example.com', format: ScanFormat.qr);
      expect(cart.state.lines, isEmpty);
      expect(cart.state.notice!.unknownCode, isNull);
      expect(cart.state.notice!.message, contains('not a product code'));
    });

    test('out of stock and archived products are not added', () async {
      await f.addPosProduct(name: 'Empty', barcode: '11110000', stock: '0');
      final old = await f.addPosProduct(name: 'Old', barcode: '22220000');
      f.products.items[old.id] = old.archived(f.clock.now());
      await ready();
      await scan('11110000');
      expect(cart.state.notice!.message, contains('out of stock'));
      await scan('22220000');
      expect(cart.state.notice!.message, contains('archived'));
      expect(cart.state.lines, isEmpty);
    });

    test('quantity cannot go beyond the stock', () async {
      await f.addPosProduct(barcode: '12345678', stock: '2');
      await ready();
      await scan('12345678');
      await scan('12345678');
      await scan('12345678');
      expect(cart.state.lines.single.input.quantity, '2');
      expect(cart.state.notice!.kind, PosNoticeKind.problem);
    });

    test('increment, decrement, manual quantity, remove and clear', () async {
      final soap = await f.addPosProduct(barcode: '12345678', selling: '10');
      await ready();
      await scan('12345678');
      await cart.increment(soap.id);
      expect(cart.state.lines.single.input.quantity, '2');
      await cart.decrement(soap.id);
      expect(cart.state.lines.single.input.quantity, '1');
      expect(await cart.updateLine(soap.id, quantity: '4'), isEmpty);
      expect(cart.state.totals!.total.minorUnits, 4000);
      expect(await cart.updateLine(soap.id, quantity: '99'), isNotEmpty);
      expect(await cart.updateLine(soap.id, quantity: 'abc'), isNotEmpty);
      expect(cart.state.lines.single.input.quantity, '4');
      await cart.decrement(soap.id); // 3
      await cart.remove(soap.id);
      expect(cart.state.isEmpty, isTrue);
      await scan('12345678');
      await cart.clear();
      expect(cart.state.isEmpty, isTrue);
      expect(cart.state.totals!.total.minorUnits, 0);
    });

    test('decrementing a line at one removes it', () async {
      final soap = await f.addPosProduct(barcode: '12345678');
      await ready();
      await scan('12345678');
      await cart.decrement(soap.id);
      expect(cart.state.isEmpty, isTrue);
    });

    test('price and discount edits follow the setting', () async {
      final soap = await f.addPosProduct(barcode: '12345678', selling: '100');
      await ready();
      await scan('12345678');
      expect(
        await cart.updateLine(soap.id, quantity: '1', unitPrice: '80'),
        isEmpty,
      );
      expect(cart.state.totals!.total.minorUnits, 8000);
      posSettings.value = const PosSettings(allowPriceEdit: false);
      await cart.reloadSettings();
      final errors = await cart.updateLine(
        soap.id,
        quantity: '1',
        unitPrice: '10',
      );
      expect(errors, isNotEmpty);
      expect(cart.state.totals!.total.minorUnits, 8000);
    });

    test('several tax rates are summed per component', () async {
      f.addTaxRate();
      await f.addPosProduct(
        name: 'A',
        barcode: '10000001',
        selling: '100',
        taxRateId: 'gst18',
      );
      await f.addPosProduct(name: 'B', barcode: '10000002', selling: '100');
      await ready();
      await scan('10000001');
      await scan('10000002');
      expect(cart.state.totals!.tax.minorUnits, 1800);
      expect(cart.state.totals!.total.minorUnits, 21800);
    });

    test('a burst of scans keeps every update', () async {
      await f.addPosProduct(name: 'A', barcode: '10000001');
      await f.addPosProduct(name: 'B', barcode: '10000002');
      await ready();
      f.clock.advance(const Duration(seconds: 5));
      final a = cart.onScan('10000001', ScanFormat.ean13);
      f.clock.advance(const Duration(seconds: 1));
      final b = cart.onScan('10000002', ScanFormat.ean13);
      await Future.wait([a, b]);
      expect(cart.state.lines.length, 2);
    });

    test('search finds products by name', () async {
      await f.addPosProduct(name: 'Green Soap', barcode: '10000001');
      await f.addPosProduct(name: 'Towel', barcode: '10000002');
      await ready();
      await cart.search('soap');
      expect(cart.state.results.map((p) => p.name).toList(), ['Green Soap']);
      await cart.search('');
      expect(cart.state.results, isEmpty);
    });

    test(
      'an unknown barcode can be assigned to a product and then sells',
      () async {
        final soap = await f.addPosProduct(name: 'Soap');
        await ready();
        await scan('55556666');
        final code = cart.state.notice!.unknownCode!;
        final found = await cart.findProducts('soap');
        expect(found.single.id, soap.id);
        expect(await cart.assignBarcode(soap.id, code), isNull);
        expect(cart.state.lines.single.key, soap.id);
        expect(f.products.items[soap.id]!.barcode, '55556666');
        await scan('55556666');
        expect(cart.state.lines.single.input.quantity, '2');
      },
    );

    test('assigning a barcode that another product has is refused', () async {
      await f.addPosProduct(name: 'A', barcode: '11112222');
      final b = await f.addPosProduct(name: 'B');
      await ready();
      expect(await cart.assignBarcode(b.id, '11112222'), isNotNull);
      expect(cart.state.lines, isEmpty);
    });

    test('the unpaid cart is saved and restored after a restart', () async {
      final soap = await f.addPosProduct(barcode: '12345678', selling: '10');
      await ready();
      await scan('12345678');
      await cart.updateLine(soap.id, quantity: '3', unitPrice: '8');
      expect(store.cart!.lines.single.quantity, '3');
      // "Restart": a new cart cubit over the same stored draft.
      final again = PosCartCubit(
        lookup: f.lookup,
        assignBarcode: AssignProductBarcode(
          products: f.products,
          audit: f.audit,
          transactions: f.posTx,
          ids: f.ids,
          clock: f.clock,
        ),
        builder: f.lineBuilder,
        stockCheck: f.stockCheck,
        products: f.products,
        customers: f.customers,
        ensureWalkIn: EnsureWalkInCustomer(
          customers: f.customers,
          settings: f.settings,
          clock: f.clock,
        ),
        settings: f.settings,
        numbering: FakeNumbering(),
        posSettings: posSettings,
        drafts: store,
        clock: f.clock,
      );
      await again.load();
      expect(again.state.lines.single.input.quantity, '3');
      expect(again.state.totals!.total.minorUnits, 2400);
      await again.close();
    });

    test(
      'restored lines that can no longer be sold are dropped with a note',
      () async {
        final soap = await f.addPosProduct(name: 'Soap', barcode: '12345678');
        await ready();
        await scan('12345678');
        f.products.items[soap.id] = soap.archived(f.clock.now());
        final again = PosCartCubit(
          lookup: f.lookup,
          assignBarcode: AssignProductBarcode(
            products: f.products,
            audit: f.audit,
            transactions: f.posTx,
            ids: f.ids,
            clock: f.clock,
          ),
          builder: f.lineBuilder,
          stockCheck: f.stockCheck,
          products: f.products,
          customers: f.customers,
          ensureWalkIn: EnsureWalkInCustomer(
            customers: f.customers,
            settings: f.settings,
            clock: f.clock,
          ),
          settings: f.settings,
          numbering: FakeNumbering(),
          posSettings: posSettings,
          drafts: store,
          clock: f.clock,
        );
        await again.load();
        expect(again.state.lines, isEmpty);
        expect(
          again.state.notice!.message,
          contains('could not be added again'),
        );
        await again.close();
      },
    );

    test('an emptied or paid cart is not restored', () async {
      await f.addPosProduct(barcode: '12345678');
      await ready();
      await scan('12345678');
      await cart.clear();
      expect(store.cart, isNull);
      await scan('12345678');
      await openFor(5000);
      await checkout.complete(lines: cart.inputs);
      expect(store.cart, isNull);
    });

    test('a paused scanner ignores scans', () async {
      await f.addPosProduct(barcode: '12345678');
      await ready();
      cart.setScannerPaused(paused: true);
      await scan('12345678');
      expect(cart.state.isEmpty, isTrue);
      cart.setScannerPaused(paused: false);
      await scan('12345678');
      expect(cart.state.lineCount, 1);
    });
  });

  group('checkout', () {
    Future<void> fullCart({String qty = '1'}) async {
      await f.addPosProduct(barcode: '12345678', selling: '50');
      await ready();
      await scan('12345678');
      if (qty != '1') {
        await cart.updateLine(cart.state.lines.single.key, quantity: qty);
      }
    }

    test('exact cash completes the sale and produces a receipt', () async {
      await fullCart();
      await openFor(5000);
      expect(checkout.state.canComplete, isTrue);
      await checkout.complete(lines: cart.inputs);
      expect(checkout.state.status, PosCheckoutStatus.completed);
      final receipt = checkout.state.receipt!;
      expect(receipt.invoice.number, isNotNull);
      expect(receipt.change.isZero, isTrue);
      expect(f.payments.items.length, 1);
    });

    test(
      'cash over the total gives change and records only the total',
      () async {
        await fullCart();
        await openFor(5000);
        checkout.setAmount(0, '100');
        expect(checkout.state.summary!.change.minorUnits, 5000);
        await checkout.complete(lines: cart.inputs);
        expect(checkout.state.receipt!.change.minorUnits, 5000);
        expect(checkout.state.receipt!.tendered.minorUnits, 10000);
        expect(f.payments.items.values.single.amount.minorUnits, 5000);
      },
    );

    test('split payment between UPI and cash', () async {
      await fullCart(qty: '2');
      await openFor(10000);
      checkout.setAmount(0, '30');
      checkout.addSplit('pm-upi');
      expect(checkout.state.entries.length, 2);
      expect(checkout.state.entries[1].text, '70.00');
      expect(checkout.state.summary!.isValid, isTrue);
      await checkout.complete(lines: cart.inputs);
      expect(f.payments.items.length, 2);
    });

    test(
      'an underpaid sale cannot be completed for a walk-in customer',
      () async {
        await fullCart();
        await openFor(5000);
        checkout.setAmount(0, '10');
        expect(checkout.state.canComplete, isFalse);
        await checkout.complete(lines: cart.inputs);
        expect(f.sales.items, isEmpty);
        expect(checkout.state.status, PosCheckoutStatus.ready);
      },
    );

    test('a double tap posts exactly one sale', () async {
      await fullCart();
      await openFor(5000);
      final first = checkout.complete(lines: cart.inputs);
      final second = checkout.complete(lines: cart.inputs);
      final third = checkout.complete(lines: cart.inputs);
      await Future.wait([first, second, third]);
      expect(f.sales.items.length, 1);
      expect(f.payments.items.length, 1);
      // Even a late extra callback after completion posts nothing.
      await checkout.complete(lines: cart.inputs);
      expect(f.sales.items.length, 1);
    });

    test('a failed sale keeps the cart and allows another try', () async {
      await fullCart();
      await openFor(5000);
      f.payments.insertFailure = const DatabaseFailure('disk full');
      await checkout.complete(lines: cart.inputs);
      expect(checkout.state.status, PosCheckoutStatus.ready);
      expect(checkout.state.message, isNotNull);
      expect(f.sales.items, isEmpty);
      expect(cart.state.lines.length, 1);
      f.payments.insertFailure = null;
      await checkout.complete(lines: cart.inputs);
      expect(checkout.state.status, PosCheckoutStatus.completed);
      expect(f.sales.items.length, 1);
    });

    test('stock that vanished in the meantime is reported by name', () async {
      await fullCart(qty: '2');
      await openFor(10000);
      await f.adjustStock(
        productId: cart.state.lines.single.key,
        direction: StockAdjustmentDirection.stockOut,
        quantity: '9',
        reason: 'sold elsewhere',
      );
      await checkout.complete(lines: cart.inputs);
      expect(checkout.state.status, PosCheckoutStatus.ready);
      expect(checkout.state.message, isNotNull);
      expect(f.sales.items, isEmpty);
    });

    test(
      'printer unavailable: the sale stays saved and printing says so',
      () async {
        await fullCart();
        posSettings.value = const PosSettings(
          printer: PrinterConfig(kind: PrinterKind.bluetooth, address: 'AA:BB'),
        );
        thermal.failConnects = 9;
        await openFor(5000);
        await checkout.complete(lines: cart.inputs);
        await checkout.printReceipt();
        expect(checkout.state.status, PosCheckoutStatus.completed);
        expect(checkout.state.printStatus, PosPrintStatus.failed);
        expect(f.sales.items.length, 1);
        expect(f.payments.items.length, 1);
      },
    );

    test('the completed sale is remembered for reprinting', () async {
      await fullCart();
      await openFor(5000);
      checkout.setAmount(0, '100');
      await checkout.complete(lines: cart.inputs);
      final saved = store.items.values.single;
      expect(saved.invoiceId, checkout.state.receipt!.invoice.id);
      expect(saved.tenderedMinor, 10000);
      expect(saved.changeMinor, 5000);
    });

    test(
      'a failure while remembering never undoes or reopens the sale',
      () async {
        await fullCart();
        await openFor(5000);
        store.failure = const DatabaseFailure('disk full');
        await checkout.complete(lines: cart.inputs);
        expect(checkout.state.status, PosCheckoutStatus.completed);
        await checkout.complete(lines: cart.inputs);
        expect(f.sales.items.length, 1);
      },
    );

    test('no printer set up: print reports it, nothing is faked', () async {
      await fullCart();
      await openFor(5000);
      await checkout.complete(lines: cart.inputs);
      await checkout.printReceipt();
      expect(checkout.state.printStatus, PosPrintStatus.failed);
      expect(checkout.state.printMessage, contains('No receipt printer'));
    });

    test(
      'auto print runs after the sale and a failure does not undo it',
      () async {
        await fullCart();
        posSettings.value = const PosSettings(
          autoPrint: true,
          printer: PrinterConfig(
            kind: PrinterKind.network,
            address: '10.0.0.5',
          ),
        );
        thermal.failWrites = 9;
        await openFor(5000);
        await checkout.complete(lines: cart.inputs);
        expect(checkout.state.status, PosCheckoutStatus.completed);
        expect(checkout.state.printStatus, PosPrintStatus.failed);
        expect(f.sales.items.length, 1);
      },
    );

    test('a successful print is reported', () async {
      await fullCart();
      posSettings.value = const PosSettings(
        printer: PrinterConfig(kind: PrinterKind.network, address: '10.0.0.5'),
      );
      await openFor(5000);
      await checkout.complete(lines: cart.inputs);
      await checkout.printReceipt();
      expect(checkout.state.printStatus, PosPrintStatus.printed);
      expect(thermal.written.length, 1);
    });
  });
}
