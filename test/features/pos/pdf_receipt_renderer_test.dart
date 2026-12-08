import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:inventrix/features/pos/data/pdf_receipt_renderer.dart';
import 'package:inventrix/features/pos/domain/entities/pos_settings.dart';
import 'package:inventrix/features/pos/domain/receipt/receipt_document.dart';

/// PDF receipts on 58 mm and 80 mm rolls.
/// (Written without a Flutter SDK: not yet executed.)
void main() {
  double widthOf(List<int> bytes) {
    final text = latin1.decode(bytes);
    final match = RegExp(r'/MediaBox\s*\[\s*0\s+0\s+([0-9.]+)\s+([0-9.]+)')
        .firstMatch(text);
    return double.parse(match!.group(1)!);
  }

  for (final width in ReceiptWidth.values) {
    test('${width.label} receipt is a PDF as wide as the paper', () async {
      final doc = ReceiptDocument(
        width: width,
        title: 'INV-1',
        lines: [
          const ReceiptLine('SHOP', bold: true, large: true),
          ReceiptLine('-' * width.columns),
          const ReceiptLine('Item 1'),
        ],
      );
      final result = await const PdfReceiptRenderer(compress: false)
          .render(doc);
      final bytes = result.valueOrNull!;
      expect(latin1.decode(bytes.sublist(0, 5)), '%PDF-');
      expect(widthOf(bytes), closeTo(width.paperMm * 72 / 25.4, 0.5));
    });
  }
}
