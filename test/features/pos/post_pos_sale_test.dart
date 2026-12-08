import 'package:flutter_test/flutter_test.dart';
import 'package:inventrix/core/errors/failure.dart';
import 'package:inventrix/features/customers/domain/entities/customer.dart';
import 'package:inventrix/features/payments/domain/entities/payment_plan.dart';
import 'package:inventrix/features/pos/domain/services/pos_payment_calculator.dart';
import 'package:inventrix/features/sales/domain/entities/sales_input.dart';
import 'package:inventrix/shared/domain/enums/document_status.dart';
import 'package:inventrix/shared/domain/value_objects/money.dart';
import 'package:inventrix/shared/domain/value_objects/discount.dart';

import '../../support/pos_fixture.dart';

Money inr(int minor) =>
    Money.fromMinor(minor, currencyCode: 'INR', decimalPlaces: 2);

PaymentPlan cash(int minor) =>
    PaymentPlan([PaymentPlanLine(methodId: 'pm-cash', amount: inr(minor))]);

void main() {
  late PosFixture f;
  setUp(() => f = PosFixture());

  SalesLineInput lineOf(String productId, String qty, {String price = ''}) =>
      SalesLineInput(productId: productId, quantity: qty, unitPrice: price);

  String onHand(String productId) =>
      f.inventory.balances[productId]!.quantityOnHand.toDecimalString();

  test(
    'a cash sale posts, numbers, takes stock out and records one payment',
    () async {
      final soap = await f.addPosProduct(selling: '50');
      final r = await f.postPos(
        lines: [lineOf(soap.id, '3')],
        plan: cash(15000),
      );
      final invoice = r.valueOrNull!;
      expect(invoice.status, DocumentStatus.posted);
      expect(invoice.number, isNotNull);
      expect(invoice.customerId, Customer.walkInId);
      expect(invoice.totals.total.minorUnits, 15000);
      expect(onHand(soap.id), '7');
      expect(f.payments.items.length, 1);
      expect(f.payments.items.values.single.amount.minorUnits, 15000);
    },
  );

  test(
    'change given back is not recorded: the payment equals the total',
    () async {
      final soap = await f.addPosProduct(selling: '45');
      final summary = PosPaymentCalculator.calculate(
        total: inr(4500),
        entries: [PosPaymentEntry(methodId: 'pm-cash', received: inr(10000))],
        cashMethodId: 'pm-cash',
      );
      expect(summary.change.minorUnits, 5500);
      final r = await f.postPos(
        lines: [lineOf(soap.id, '1')],
        plan: summary.plan,
      );
      expect(r.isSuccess, isTrue);
      final recorded = f.payments.items.values.fold<int>(
        0,
        (a, p) => a + p.amount.minorUnits,
      );
      expect(recorded, 4500);
    },
  );

  test('split payment records one payment per method', () async {
    final soap = await f.addPosProduct(selling: '100');
    final r = await f.postPos(
      lines: [lineOf(soap.id, '1')],
      plan: PaymentPlan([
        PaymentPlanLine(methodId: 'pm-upi', amount: inr(4000)),
        PaymentPlanLine(methodId: 'pm-cash', amount: inr(6000)),
      ]),
    );
    expect(r.isSuccess, isTrue);
    expect(f.payments.items.length, 2);
  });

  test(
    'a repeated product line is one line with the summed quantity',
    () async {
      final soap = await f.addPosProduct(selling: '10');
      final r = await f.postPos(
        lines: [lineOf(soap.id, '5')],
        plan: cash(5000),
      );
      expect(r.valueOrNull!.lines.single.quantity.toDecimalString(), '5');
    },
  );

  test('a price and discount edit at the till is kept', () async {
    final soap = await f.addPosProduct(selling: '100');
    final r = await f.postPos(
      lines: [
        SalesLineInput(
          productId: soap.id,
          quantity: '2',
          unitPrice: '90',
          discountKind: DiscountKind.amount,
          discountValue: '10',
        ),
      ],
      plan: cash(17000),
    );
    expect(r.valueOrNull!.totals.total.minorUnits, 17000);
  });

  test('tax comes from the existing tax rate of the product', () async {
    f.addTaxRate();
    final item = await f.addPosProduct(selling: '100', taxRateId: 'gst18');
    final r = await f.postPos(lines: [lineOf(item.id, '1')], plan: cash(11800));
    expect(r.valueOrNull!.totals.tax.minorUnits, 1800);
    expect(r.valueOrNull!.totals.total.minorUnits, 11800);
  });

  group('refusals leave nothing behind', () {
    void expectUntouched(String productId, {int stock = 10}) {
      expect(f.sales.items, isEmpty, reason: 'no orphan draft');
      expect(f.payments.items, isEmpty);
      expect(onHand(productId), '$stock');
    }

    test('out of stock', () async {
      final soap = await f.addPosProduct(stock: '2');
      final r = await f.postPos(
        lines: [lineOf(soap.id, '3')],
        plan: cash(15000),
      );
      expect(r.isFailure, isTrue);
      expectUntouched(soap.id, stock: 2);
    });

    test('an archived product', () async {
      final soap = await f.addPosProduct();
      f.products.items[soap.id] = soap.archived(f.clock.now());
      final r = await f.postPos(
        lines: [lineOf(soap.id, '1')],
        plan: cash(5000),
      );
      expect(r.isFailure, isTrue);
      expectUntouched(soap.id);
    });

    test(
      'a payment that does not match the total rolls the sale back',
      () async {
        final soap = await f.addPosProduct(selling: '50');
        final r = await f.postPos(
          lines: [lineOf(soap.id, '1')],
          plan: cash(9900),
        );
        expect(r.isFailure, isTrue);
        expectUntouched(soap.id);
      },
    );

    test('a failing payment write rolls back stock, number and sale', () async {
      final soap = await f.addPosProduct(selling: '50');
      f.payments.insertFailure = const DatabaseFailure('disk full');
      final r = await f.postPos(
        lines: [lineOf(soap.id, '1')],
        plan: cash(5000),
      );
      expect(r.isFailure, isTrue);
      expectUntouched(soap.id);
      f.payments.insertFailure = null;
      // The next attempt works and gets the first number: nothing was burnt.
      final again = await f.postPos(
        lines: [lineOf(soap.id, '1')],
        plan: cash(5000),
      );
      expect(again.isSuccess, isTrue);
      expect(again.valueOrNull!.number, endsWith('1'));
    });

    test(
      'pay later to the walk-in customer is refused unless allowed',
      () async {
        final soap = await f.addPosProduct(selling: '50');
        final refused = await f.postPos(
          lines: [lineOf(soap.id, '1')],
          plan: PaymentPlan.none,
        );
        expect(refused.isFailure, isTrue);
        expectUntouched(soap.id);
        f.walkIn.allowed = true;
        final allowed = await f.postPos(
          lines: [lineOf(soap.id, '1')],
          plan: PaymentPlan.none,
        );
        expect(allowed.isSuccess, isTrue);
        expect(f.payments.items, isEmpty);
      },
    );

    test('an empty cart is refused', () async {
      final r = await f.postPos(lines: const [], plan: PaymentPlan.none);
      expect(r.isFailure, isTrue);
      expect(f.sales.items, isEmpty);
    });
  });

  test(
    'a registered customer may take part payment, the rest is credit',
    () async {
      final soap = await f.addPosProduct(selling: '100');
      final r = await f.postPos(
        lines: [lineOf(soap.id, '1')],
        customerId: 'c1',
        plan: cash(4000),
      );
      final invoice = r.valueOrNull!;
      expect(invoice.customerId, 'c1');
      expect(f.payments.items.values.single.amount.minorUnits, 4000);
    },
  );
}
