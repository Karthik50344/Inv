import 'package:flutter_test/flutter_test.dart';
import 'package:inventrix/features/pos/domain/services/pos_payment_calculator.dart';
import 'package:inventrix/shared/domain/value_objects/money.dart';

Money inr(int minor) =>
    Money.fromMinor(minor, currencyCode: 'INR', decimalPlaces: 2);

PosPaymentSummary calc(
  int total,
  List<(String, int)> entries, {
  bool later = false,
}) => PosPaymentCalculator.calculate(
  total: inr(total),
  entries: [
    for (final e in entries)
      PosPaymentEntry(methodId: e.$1, received: inr(e.$2)),
  ],
  cashMethodId: 'cash',
  payLaterAllowed: later,
);

void main() {
  test('exact cash settles the sale with no change', () {
    final s = calc(10000, [('cash', 10000)]);
    expect(s.isValid, isTrue);
    expect(s.change.minorUnits, 0);
    expect(s.balanceDue.minorUnits, 0);
    expect(s.planLines.single.amount.minorUnits, 10000);
  });

  test('excess cash is change and is never recorded as a payment', () {
    final s = calc(8750, [('cash', 10000)]);
    expect(s.tendered.minorUnits, 10000);
    expect(s.change.minorUnits, 1250);
    expect(s.applied.minorUnits, 8750);
    expect(s.planLines.single.amount.minorUnits, 8750);
    expect(s.plan.paidTotal(inr(8750)).minorUnits, 8750);
    expect(s.plan.problemFor(inr(8750)), isNull);
  });

  test('split payment: UPI first, cash covers the rest and gives change', () {
    final s = calc(10000, [('upi', 4000), ('cash', 7000)]);
    expect(s.change.minorUnits, 1000);
    expect(
      s.planLines.map((l) => '${l.methodId}:${l.amount.minorUnits}').toList(),
      ['upi:4000', 'cash:6000'],
    );
    expect(s.applied.minorUnits, 10000);
  });

  test('non-cash payments cannot exceed the total', () {
    final s = calc(5000, [('card', 6000)]);
    expect(s.isValid, isFalse);
    expect(s.planLines, isEmpty);
  });

  test(
    'card plus cash where the card already covers everything: cash is change',
    () {
      final s = calc(5000, [('card', 5000), ('cash', 500)]);
      expect(s.isValid, isTrue);
      expect(s.change.minorUnits, 500);
      expect(s.planLines.length, 1);
    },
  );

  test('less than the total is refused unless pay later is allowed', () {
    final refused = calc(10000, [('cash', 4000)]);
    expect(refused.isValid, isFalse);
    expect(refused.balanceDue.minorUnits, 6000);
    final allowed = calc(10000, [('cash', 4000)], later: true);
    expect(allowed.isValid, isTrue);
    expect(allowed.balanceDue.minorUnits, 6000);
    expect(allowed.plan.creditFor(inr(10000)).minorUnits, 6000);
  });

  test('nothing received with pay later puts the whole sale on credit', () {
    final s = calc(10000, [], later: true);
    expect(s.isValid, isTrue);
    expect(s.plan.isEmpty, isTrue);
    expect(s.balanceDue.minorUnits, 10000);
  });

  test('the same method entered twice is added together', () {
    final s = calc(10000, [('upi', 3000), ('upi', 7000)]);
    expect(s.planLines.single.amount.minorUnits, 10000);
  });

  test('negative amounts and blank methods are refused', () {
    expect(calc(1000, [('cash', -1)]).isValid, isFalse);
    expect(calc(1000, [('', 1000)]).isValid, isFalse);
  });

  test('a free sale needs no payment', () {
    final s = calc(0, []);
    expect(s.isValid, isTrue);
    expect(s.plan.isEmpty, isTrue);
  });
}
