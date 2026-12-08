import 'package:flutter_test/flutter_test.dart';
import 'package:inventrix/app/theme/app_theme.dart';
import 'package:inventrix/features/pos/domain/entities/pos_settings.dart';
import 'package:inventrix/features/pos/domain/receipt/receipt_document.dart';
import 'package:inventrix/features/pos/presentation/bloc/pos_cart_cubit.dart';
import 'package:inventrix/features/pos/presentation/widgets/pos_cart_panel.dart';
import 'package:inventrix/features/pos/presentation/widgets/pos_totals_card.dart';
import 'package:inventrix/features/pos/presentation/widgets/receipt_preview.dart';
import 'package:inventrix/features/sales/domain/entities/sales_input.dart';
import 'package:inventrix/features/sales/domain/services/invoice_tax_summary.dart';
import 'package:inventrix/features/sales/domain/entities/sales_totals.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/data_test_support.dart' show product;
import '../../support/invoice_fixtures.dart';

/// Widgets of the POS screen that need no camera or database.
/// (Written without a Flutter SDK: not yet executed.)
void main() {
  Widget host(Widget child) => MaterialApp(
    theme: AppTheme.light(),
    home: Scaffold(body: SingleChildScrollView(child: child)),
  );

  testWidgets('totals show the grand total and CGST/SGST rows', (tester) async {
    final inv = invoice([
      line(
        1,
        10000,
        1800,
        components: [
          comp('CGST', 'cgst', 900, 10000, 900),
          comp('SGST', 'sgst', 900, 10000, 900),
        ],
      ),
    ]);
    await tester.pumpWidget(
      host(
        PosTotalsCard(
          totals: inv.totals,
          taxSummary: InvoiceTaxSummary.fromInvoice(inv),
        ),
      ),
    );
    expect(find.byKey(const Key('pos_grand_total')), findsOneWidget);
    expect(find.text('CGST 9%'), findsOneWidget);
    expect(find.text('SGST 9%'), findsOneWidget);
    expect(find.text('Total tax'), findsOneWidget);
  });

  testWidgets('the compact totals hide the detail rows', (tester) async {
    final inv = invoice([line(1, 10000, 0)]);
    await tester.pumpWidget(
      host(PosTotalsCard(totals: inv.totals, taxSummary: null, compact: true)),
    );
    expect(find.text('Subtotal'), findsNothing);
    expect(find.byKey(const Key('pos_grand_total')), findsOneWidget);
  });

  testWidgets('an empty cart explains how to start', (tester) async {
    await tester.pumpWidget(
      host(
        SizedBox(
          height: 400,
          child: PosCartList(
            lines: const [],
            onIncrement: (_) {},
            onDecrement: (_) {},
            onRemove: (_) {},
            onEdit: (_) {},
          ),
        ),
      ),
    );
    expect(find.text('The cart is empty'), findsOneWidget);
  });

  testWidgets('cart tiles call back for plus, minus, remove and edit', (
    tester,
  ) async {
    final p = product(id: 'p1', name: 'Hammer');
    final calls = <String>[];
    await tester.pumpWidget(
      host(
        SizedBox(
          height: 400,
          child: PosCartList(
            lines: [
              PosCartLine(
                input: SalesLineInput(productId: 'p1', quantity: '2'),
                product: p,
              ),
            ],
            onIncrement: (k) => calls.add('+$k'),
            onDecrement: (k) => calls.add('-$k'),
            onRemove: (k) => calls.add('x$k'),
            onEdit: (k) => calls.add('e$k'),
          ),
        ),
      ),
    );
    expect(find.text('Hammer'), findsOneWidget);
    await tester.tap(find.byKey(const Key('pos_plus_p1')));
    await tester.tap(find.byKey(const Key('pos_minus_p1')));
    await tester.tap(find.byKey(const Key('pos_remove_p1')));
    await tester.tap(find.byKey(const Key('pos_qty_p1')));
    expect(calls, ['+p1', '-p1', 'xp1', 'ep1']);
  });

  testWidgets('the receipt preview draws every line', (tester) async {
    const doc = ReceiptDocument(
      width: ReceiptWidth.mm58,
      title: 't',
      lines: [
        ReceiptLine('SHOP', bold: true),
        ReceiptLine('Item 1'),
        ReceiptLine(''),
      ],
    );
    await tester.pumpWidget(host(const ReceiptPreview(document: doc)));
    expect(find.text('SHOP'), findsOneWidget);
    expect(find.text('Item 1'), findsOneWidget);
  });
}
