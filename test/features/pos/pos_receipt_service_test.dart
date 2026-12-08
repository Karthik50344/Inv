import 'package:flutter_test/flutter_test.dart';
import 'package:inventrix/core/errors/failure.dart';
import 'package:inventrix/features/pos/domain/entities/pos_saved_receipt.dart';
import 'package:inventrix/features/pos/domain/entities/pos_settings.dart';
import 'package:inventrix/features/pos/domain/receipt/pos_sale_receipt.dart';
import 'package:inventrix/features/pos/domain/receipt/receipt_composer.dart';
import 'package:inventrix/features/pos/domain/usecases/pos_receipt_service.dart';
import 'package:inventrix/shared/domain/value_objects/money.dart';

import '../../support/fakes.dart';
import '../../support/invoice_fixtures.dart';
import '../../support/pos_fixture.dart';
import '../../support/sales_fakes.dart';

String bare(Money m) => m.toPlainString();
String when(DateTime d) => 'now';

void main() {
  late FakePosSettingsRepository pos;
  late FakeThermalTransport thermal;
  late FakeSalesRepository sales;
  late FakePosReceiptRepository store;
  late FakeSystemPrint system;
  late FakeReceiptPdf pdf;
  late FakeInvoiceFileSharer sharer;
  late PosReceiptService service;
  late PosSaleReceipt sale;

  setUp(() {
    pos = FakePosSettingsRepository();
    thermal = FakeThermalTransport();
    sales = FakeSalesRepository();
    store = FakePosReceiptRepository();
    system = FakeSystemPrint();
    pdf = FakeReceiptPdf();
    sharer = FakeInvoiceFileSharer();
    service = PosReceiptService(
      settings: FakeSettingsRepository(),
      posSettings: pos,
      composer: const ReceiptComposer(formatMoney: bare, formatDateTime: when),
      pdf: pdf,
      sharer: sharer,
      thermal: thermal,
      system: system,
      sales: sales,
      store: store,
      clock: FakeClock(),
    );
    sale = PosSaleReceipt(
      invoice: invoice([line(1, 10000, 0)]),
      payments: [ReceiptPayment(methodName: 'Cash', received: inr(10000))],
      tendered: inr(10000),
      change: inr(0),
      balanceDue: inr(0),
    );
  });

  test(
    'without a printer nothing is printed and the reason is clear',
    () async {
      final r = await service.print(sale);
      expect(r.failureOrNull, isA<ValidationFailure>());
      expect(r.failureOrNull!.userMessage, contains('No receipt printer'));
      expect(thermal.written, isEmpty);
      expect(system.jobs, isEmpty);
    },
  );

  test('a bluetooth printer without an address is refused', () async {
    pos.value = const PosSettings(
      printer: PrinterConfig(kind: PrinterKind.bluetooth),
    );
    expect((await service.print(sale)).isFailure, isTrue);
    expect(thermal.connects, 0);
  });

  test('a thermal printer receives ESC/POS bytes', () async {
    pos.value = const PosSettings(
      printer: PrinterConfig(
        kind: PrinterKind.network,
        address: '192.168.1.50',
      ),
    );
    final r = await service.print(sale);
    expect(r.isSuccess, isTrue);
    expect(thermal.written.length, 1);
    expect(thermal.written.single.sublist(0, 2), [0x1B, 0x40]);
  });

  test(
    'a dropped connection is reconnected once and the receipt still prints',
    () async {
      pos.value = const PosSettings(
        printer: PrinterConfig(
          kind: PrinterKind.bluetooth,
          address: 'AA:BB:CC:DD:EE:FF',
        ),
      );
      thermal.failWrites = 1;
      final r = await service.print(sale);
      expect(r.isSuccess, isTrue);
      expect(thermal.connects, 2);
      expect(thermal.disconnects, greaterThan(0));
      expect(thermal.written.length, 1);
    },
  );

  test(
    'a printer that stays unavailable gives a failure, not a false success',
    () async {
      pos.value = const PosSettings(
        printer: PrinterConfig(
          kind: PrinterKind.bluetooth,
          address: 'AA:BB:CC:DD:EE:FF',
        ),
      );
      thermal.failConnects = 5;
      final r = await service.print(sale);
      expect(r.isFailure, isTrue);
      expect(r.failureOrNull!.userMessage, contains('connect'));
      expect(thermal.written, isEmpty);
    },
  );

  test('the system dialog path renders a PDF of the paper width', () async {
    pos.value = const PosSettings(
      receiptWidth: ReceiptWidth.mm58,
      printer: PrinterConfig(kind: PrinterKind.system),
    );
    final r = await service.print(sale);
    expect(r.isSuccess, isTrue);
    expect(system.jobs.single.widthMm, 58);
    expect(pdf.last!.width, ReceiptWidth.mm58);
  });

  test('a cancelled system print is reported as not printed', () async {
    pos.value = const PosSettings(
      printer: PrinterConfig(kind: PrinterKind.system),
    );
    system.failure = const ValidationFailure('Printing was cancelled.');
    expect((await service.print(sale)).isFailure, isTrue);
  });

  test(
    'a printer reporting no paper is not retried and nothing is written',
    () async {
      pos.value = const PosSettings(
        printer: PrinterConfig(kind: PrinterKind.network, address: '10.0.0.9'),
      );
      thermal.notReady = const ValidationFailure(
        'The printer is out of paper.',
      );
      final r = await service.print(sale);
      expect(r.failureOrNull!.userMessage, contains('out of paper'));
      expect(thermal.connects, 1);
      expect(thermal.written, isEmpty);
    },
  );

  test(
    'a remembered sale can be loaded again with cash received and change',
    () async {
      sales.items[sale.invoice.id] = sale.invoice;
      final withChange = PosSaleReceipt(
        invoice: sale.invoice,
        payments: [ReceiptPayment(methodName: 'Cash', received: inr(20000))],
        tendered: inr(20000),
        change: inr(10000),
        balanceDue: inr(0),
      );
      await service.remember(withChange);
      final list = (await service.recent()).valueOrNull!;
      expect(list.single.number, sale.invoice.displayNumber);
      final loaded = (await service.load(sale.invoice.id)).valueOrNull!;
      expect(loaded.tendered.minorUnits, 20000);
      expect(loaded.change.minorUnits, 10000);
      expect(loaded.payments.single.methodName, 'Cash');
      final doc = (await service.compose(loaded)).valueOrNull!;
      expect(doc.plainText, contains('Change due'));
    },
  );

  test(
    'a sale without remembered details still reprints, without payment lines',
    () async {
      sales.items[sale.invoice.id] = sale.invoice;
      final loaded = (await service.load(sale.invoice.id)).valueOrNull!;
      expect(loaded.payments, isEmpty);
      final doc = (await service.compose(loaded)).valueOrNull!;
      expect(doc.plainText, isNot(contains('Change due')));
      expect((await service.load('missing')).isFailure, isTrue);
    },
  );

  test('only the newest receipts are kept', () async {
    for (var i = 0; i < 55; i++) {
      await store.save(
        PosReceiptExtras(
          invoiceId: 'i$i',
          number: 'N$i',
          totalMinor: 1,
          payments: const [],
          tenderedMinor: 0,
          changeMinor: 0,
          balanceMinor: 0,
          savedAtMs: i,
        ),
      );
    }
    expect(store.items.length, 50);
    expect((await store.recent()).valueOrNull!.first.invoiceId, 'i54');
  });

  test('receipt details survive encoding', () {
    final x = PosReceiptExtras(
      invoiceId: 'a',
      number: 'INV-1',
      totalMinor: 5,
      payments: const [(name: 'Cash', minor: 9)],
      tenderedMinor: 9,
      changeMinor: 4,
      balanceMinor: 0,
      savedAtMs: 7,
    );
    expect(PosReceiptExtras.decode(x.encode()), x);
    expect(PosReceiptExtras.decode('nonsense'), isNull);
  });

  test('sharing works without any printer', () async {
    final r = await service.share(sale);
    expect(r.isSuccess, isTrue);
    expect(sharer.shared.single.fileName, 'receipt-INV-000001.pdf');
  });

  test('a PDF failure is reported when sharing', () async {
    pdf.failure = const UnexpectedFailure('pdf');
    expect((await service.share(sale)).isFailure, isTrue);
    expect(sharer.shared, isEmpty);
  });

  test('test print uses the configured width', () async {
    pos.value = const PosSettings(
      receiptWidth: ReceiptWidth.mm58,
      printer: PrinterConfig(kind: PrinterKind.network, address: '10.0.0.9'),
    );
    expect((await service.testPrint()).isSuccess, isTrue);
    expect(thermal.written.length, 1);
  });
}
