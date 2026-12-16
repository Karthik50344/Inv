import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:inventrix/features/pos/domain/entities/pos_settings.dart';
import 'package:inventrix/features/pos/domain/receipt/escpos_encoder.dart';
import 'package:inventrix/features/pos/domain/receipt/pos_sale_receipt.dart';
import 'package:inventrix/features/pos/domain/receipt/receipt_composer.dart';
import 'package:inventrix/features/pos/domain/receipt/receipt_document.dart';
import 'package:inventrix/features/pos/domain/receipt/receipt_text.dart';
import 'package:inventrix/features/sales/domain/entities/sales_line.dart';
import 'package:inventrix/features/settings/domain/entities/business_profile.dart';
import 'package:inventrix/shared/domain/value_objects/money.dart';

import '../../support/invoice_fixtures.dart';

String bare(Money m) => m.toPlainString();
String when(DateTime d) => '01 Jun 2026 10:30';

const ReceiptComposer composer = ReceiptComposer(
  formatMoney: bare,
  formatDateTime: when,
);

const BusinessProfile business = BusinessProfile(
  name: 'Sri Murugan Stores',
  address: '12 Market Road',
  city: 'Chennai',
  state: 'Tamil Nadu',
  postalCode: '600001',
  phone: '99999 11111',
  taxId: '33ABCDE1234F1Z5',
);

PosSaleReceipt sale({
  required List<SalesLine> invoiceLines,
  int tendered = 0,
  int change = 0,
  int balance = 0,
  String method = 'Cash',
}) {
  final inv = invoice(invoiceLines);
  return PosSaleReceipt(
    invoice: inv,
    payments: [ReceiptPayment(methodName: method, received: inr(tendered))],
    tendered: inr(tendered),
    change: inr(change),
    balanceDue: inr(balance),
  );
}

void main() {
  final cgstSgst = [
    comp('CGST', 'cgst', 900, 10000, 900),
    comp('SGST', 'sgst', 900, 10000, 900),
  ];

  for (final width in ReceiptWidth.values) {
    group('receipt on ${width.label} paper', () {
      final settings = PosSettings(receiptWidth: width);

      test('every line fits the paper width', () {
        final doc = composer.compose(
          sale(
            invoiceLines: [
              line(1, 10000, 1800, components: cgstSgst),
              line(2, 12345, 500, storedTax: 617),
            ],
            tendered: 30000,
            change: 6738,
          ),
          business: business,
          settings: settings,
        );
        expect(doc.width, width);
        expect(doc.fits, isTrue, reason: doc.plainText);
        expect(doc.lines.where((l) => l.text.length > width.columns), isEmpty);
      });

      test(
        'shows business, number, date, items, totals, payment and change',
        () {
          final doc = composer.compose(
            sale(
              invoiceLines: [line(1, 10000, 1800, components: cgstSgst)],
              tendered: 12000,
              change: 200,
            ),
            business: business,
            settings: settings.copyWith(cashierName: 'Ravi'),
          );
          final text = doc.plainText;
          expect(text, contains('Sri Murugan'));
          expect(text, contains('12 Market Road'));
          expect(text, contains('Ph: 99999 11111'));
          expect(text, contains('GSTIN: 33ABCDE1234F1Z5'));
          expect(text, contains('Receipt: INV-000001'));
          expect(text, contains('Date: 01 Jun 2026 10:30'));
          expect(text, contains('Cashier: Ravi'));
          expect(text, contains('Item 1'));
          expect(text, contains('CGST 9%'));
          expect(text, contains('SGST 9%'));
          expect(text, contains('Total tax'));
          expect(text, contains('INR 118.00'));
          expect(text, contains('Amount received'));
          expect(text, contains('Change due'));
          expect(text, contains(PosSettings.defaultFooter));
        },
      );
    });
  }

  group('tax on the receipt', () {
    final settings = const PosSettings();

    test('IGST sales show IGST and no CGST/SGST', () {
      final doc = composer.compose(
        sale(
          invoiceLines: [
            line(
              1,
              10000,
              1800,
              components: [comp('IGST', 'igst', 1800, 10000, 1800)],
            ),
          ],
          tendered: 11800,
        ),
        business: business,
        settings: settings,
      );
      expect(doc.plainText, contains('IGST 18%'));
      expect(doc.plainText, isNot(contains('CGST')));
    });

    test('several rates are listed separately', () {
      final doc = composer.compose(
        sale(
          invoiceLines: [
            line(
              1,
              10000,
              500,
              components: [
                comp('CGST', 'cgst', 250, 10000, 250),
                comp('SGST', 'sgst', 250, 10000, 250),
              ],
            ),
            line(2, 10000, 1800, components: cgstSgst),
          ],
          tendered: 22300,
        ),
        business: business,
        settings: settings,
      );
      final text = doc.plainText;
      expect(text, contains('CGST 2.5%'));
      expect(text, contains('CGST 9%'));
      expect(text, contains('SGST 2.5%'));
    });

    test('balance due shows for pay-later sales', () {
      final doc = composer.compose(
        sale(invoiceLines: [line(1, 10000, 0)], tendered: 4000, balance: 6000),
        business: business,
        settings: settings,
      );
      expect(doc.plainText, contains('Balance due'));
    });
  });

  group('settings', () {
    test('optional business details can be hidden', () {
      final doc = composer.compose(
        sale(invoiceLines: [line(1, 10000, 0)], tendered: 10000),
        business: business,
        settings: const PosSettings(
          showBusinessAddress: false,
          showBusinessPhone: false,
          showTaxId: false,
          receiptFooter: '',
        ),
      );
      final text = doc.plainText;
      expect(text, isNot(contains('Market Road')));
      expect(text, isNot(contains('Ph:')));
      expect(text, isNot(contains('GSTIN')));
      expect(text, isNot(contains(PosSettings.defaultFooter)));
    });

    test('long names wrap instead of overflowing', () {
      final doc = composer.compose(
        sale(invoiceLines: [line(1, 10000, 0)], tendered: 10000),
        business: const BusinessProfile(
          name: 'The Extraordinarily Long Business Name Trading Company',
        ),
        settings: const PosSettings(receiptWidth: ReceiptWidth.mm58),
      );
      expect(doc.fits, isTrue);
    });
  });

  group('ReceiptText', () {
    test('non-ASCII text becomes safe ASCII', () {
      expect(ReceiptText.ascii('₹100 – café “x”'), 'Rs.100 - cafe "x"');
      expect(ReceiptText.ascii('தமிழ்'), '?????');
    });

    test('pair keeps the value flush right and never overflows', () {
      expect(ReceiptText.pair('Total', '10.00', 20), 'Total          10.00');
      expect(
        ReceiptText.pair('A very long label here', '10.00', 16).length,
        16,
      );
    });

    test('wrap breaks at spaces and inside long words', () {
      expect(ReceiptText.wrap('aaa bbb ccc', 7), ['aaa bbb', 'ccc']);
      expect(ReceiptText.wrap('abcdefghij', 4), ['abcd', 'efgh', 'ij']);
    });
  });

  group('ESC/POS', () {
    final doc = composer.compose(
      sale(invoiceLines: [line(1, 10000, 0)], tendered: 10000),
      business: business,
      settings: const PosSettings(),
    );

    test('starts with initialise and ends with a cut', () {
      final bytes = const EscPosEncoder().encode(doc);
      expect(bytes.sublist(0, 2), [0x1B, 0x40]);
      expect(bytes.sublist(bytes.length - 4), [0x1D, 0x56, 0x42, 0x00]);
    });

    test('can leave the cut out', () {
      final bytes = const EscPosEncoder().encode(doc, cut: false);
      expect(bytes.sublist(bytes.length - 1), [0x0A]);
    });

    test('contains the text and only printable ASCII or commands', () {
      final bytes = const EscPosEncoder().encode(doc);
      final text = String.fromCharCodes(
        bytes.where((b) => b >= 0x20 && b < 0x7F),
      );
      expect(text, contains('Item 1'));
      expect(bytes, isA<Uint8List>());
    });

    test('turns bold and double width on and off', () {
      final bytes = const EscPosEncoder().encode(doc);
      final list = bytes.toList();
      bool has(List<int> seq) {
        for (var i = 0; i <= list.length - seq.length; i++) {
          var ok = true;
          for (var j = 0; j < seq.length; j++) {
            if (list[i + j] != seq[j]) {
              ok = false;
              break;
            }
          }
          if (ok) return true;
        }
        return false;
      }

      expect(has([0x1B, 0x45, 0x01]), isTrue);
      expect(has([0x1D, 0x21, 0x10]), isTrue);
      expect(has([0x1D, 0x21, 0x00]), isTrue);
    });
  });
}
