import 'package:flutter_test/flutter_test.dart';
import 'package:inventrix/features/pos/data/drift_pos_receipt_repository.dart';
import 'package:inventrix/features/pos/data/drift_pos_settings_repository.dart';
import 'package:inventrix/features/pos/domain/entities/pos_saved_receipt.dart';
import 'package:inventrix/features/pos/domain/entities/pos_settings.dart';

import '../core/database/database_test_helpers.dart';
import 'data_test_support.dart';

/// POS storage on a real in-memory SQLite database: the barcode / SKU
/// lookup behind scanning and the settings rows.
/// (Written without a Flutter SDK: not yet executed.)
void main() {
  late DataHarness h;

  setUp(() async {
    h = DataHarness();
    await h.db.initialize();
    await h.units.create(unit());
  });
  tearDown(() => h.close());

  group('ProductRepository.findByCode', () {
    test(
      'finds by barcode, by SKU in any case, and archived products',
      () async {
        await h.products.create(
          product(id: 'p1', sku: 'SKU-1', barcode: '8901234567890'),
        );
        await h.products.create(product(id: 'p2', sku: 'SKU-2', archived: t0));
        expect(
          (await h.products.findByCode(['8901234567890'])).valueOrNull!.id,
          'p1',
        );
        expect((await h.products.findByCode(['sku-1'])).valueOrNull!.id, 'p1');
        expect(
          (await h.products.findByCode(['SKU-2'])).valueOrNull!.isArchived,
          isTrue,
        );
        expect((await h.products.findByCode(['nothing'])).valueOrNull, isNull);
        expect((await h.products.findByCode([])).valueOrNull, isNull);
      },
    );

    test(
      'a barcode match wins over a SKU match and tries codes in order',
      () async {
        await h.products.create(product(id: 'p1', sku: 'ABCD1234'));
        await h.products.create(
          product(id: 'p2', sku: 'SKU-2', barcode: 'ABCD1234'),
        );
        expect(
          (await h.products.findByCode(['ABCD1234'])).valueOrNull!.id,
          'p2',
        );
        await h.products.create(
          product(id: 'p3', sku: 'SKU-3', barcode: '042100005264'),
        );
        expect(
          (await h.products.findByCode(['0042100005264', '042100005264']))
              .valueOrNull!
              .id,
          'p3',
        );
      },
    );

    test(
      'the database refuses a second product with the same barcode',
      () async {
        await h.products.create(
          product(id: 'p1', sku: 'SKU-1', barcode: '12345678'),
        );
        final second = await h.products.create(
          product(id: 'p2', sku: 'SKU-2', barcode: '12345678'),
        );
        expect(second.isFailure, isTrue);
      },
    );
  });

  group('DriftPosSettingsRepository', () {
    test('a fresh database gives the defaults and adds no rows', () async {
      final repo = DriftPosSettingsRepository(h.db);
      expect((await repo.load()).valueOrNull, const PosSettings());
    });

    test('settings round-trip', () async {
      final repo = DriftPosSettingsRepository(h.db);
      final saved = await repo.update(
        (s) => s.copyWith(
          receiptWidth: ReceiptWidth.mm58,
          billingMode: BillingMode.pos,
          receiptFooter: '  Come again  ',
          cashierName: 'Ravi',
          allowPriceEdit: false,
          autoPrint: true,
          sameCodeCooldownMs: 2500,
          printer: const PrinterConfig(
            kind: PrinterKind.network,
            address: ' 192.168.1.50 ',
            port: 9101,
            name: 'Counter',
          ),
        ),
      );
      expect(saved.isSuccess, isTrue);
      final loaded = (await repo.load()).valueOrNull!;
      expect(loaded.receiptWidth, ReceiptWidth.mm58);
      expect(loaded.billingMode, BillingMode.pos);
      expect(loaded.receiptFooter, 'Come again');
      expect(loaded.allowPriceEdit, isFalse);
      expect(loaded.printer.address, '192.168.1.50');
      expect(loaded.printer.port, 9101);
      expect(loaded, saved.valueOrNull);
    });

    test('unreadable stored values fall back to the defaults', () async {
      await h.db.customStatement(
        "INSERT INTO app_settings (key, value, updated_at) VALUES "
        "('pos_receipt_width','tiny',0),('pos_scan_cooldown_ms','abc',0),"
        "('pos_printer_port','99999',0),('pos_printer_kind','laser',0)",
      );
      final loaded = (await DriftPosSettingsRepository(
        h.db,
      ).load()).valueOrNull!;
      expect(loaded.receiptWidth, ReceiptWidth.mm80);
      expect(loaded.sameCodeCooldownMs, PosSettings.defaultCooldownMs);
      expect(loaded.printer.port, PrinterConfig.defaultPort);
      expect(loaded.printer.kind, PrinterKind.none);
    });
  });

  group('DriftPosReceiptRepository', () {
    PosReceiptExtras extras(String id, int at) => PosReceiptExtras(
      invoiceId: id,
      number: 'N-$id',
      totalMinor: 100,
      payments: const [(name: 'Cash', minor: 200)],
      tenderedMinor: 200,
      changeMinor: 100,
      balanceMinor: 0,
      savedAtMs: at,
    );

    test('keeps the newest receipts and finds each by invoice', () async {
      final repo = DriftPosReceiptRepository(h.db);
      for (var i = 0; i < 4; i++) {
        await repo.save(extras('i$i', i), keep: 3);
      }
      final recent = (await repo.recent()).valueOrNull!;
      expect(recent.map((e) => e.invoiceId).toList(), ['i3', 'i2', 'i1']);
      expect((await repo.find('i0')).valueOrNull, isNull);
      expect((await repo.find('i3')).valueOrNull!.changeMinor, 100);
    });

    test('the unpaid cart round-trips and an empty cart removes it', () async {
      final repo = DriftPosReceiptRepository(h.db);
      const draft = PosCartDraft(
        customerId: 'c1',
        lines: [
          (
            productId: 'p1',
            quantity: '2',
            unitPrice: '',
            discountKind: 'none',
            discountValue: '',
          ),
        ],
      );
      await repo.saveCart(draft);
      expect((await repo.loadCart()).valueOrNull, draft);
      await repo.saveCart(const PosCartDraft());
      expect((await repo.loadCart()).valueOrNull, isNull);
    });
  });
}
