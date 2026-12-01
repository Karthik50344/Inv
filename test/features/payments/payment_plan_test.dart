import 'package:flutter_test/flutter_test.dart';
import 'package:inventrix/features/payments/domain/entities/payment_plan.dart';
import 'package:inventrix/shared/domain/value_objects/money.dart';

Money inr(int minor) =>
    Money.fromMinor(minor, currencyCode: 'INR', decimalPlaces: 2);

PaymentPlanLine line(String method, int minor) =>
    PaymentPlanLine(methodId: method, amount: inr(minor));

void main() {
  group('PaymentPlan', () {
    test('credit is what the payments do not cover (3,000 = 500 + 500 + 2,000)',
        () {
      final plan = PaymentPlan([line('cash', 50000), line('upi', 50000)]);
      final total = inr(300000);
      expect(plan.paidTotal(total), inr(100000));
      expect(plan.creditFor(total), inr(200000));
      expect(plan.paidTotal(total) + plan.creditFor(total), total);
      expect(plan.problemFor(total), isNull);
    });

    test('an empty plan puts everything on credit', () {
      final total = inr(12345);
      expect(PaymentPlan.none.isEmpty, isTrue);
      expect(PaymentPlan.none.paidTotal(total), inr(0));
      expect(PaymentPlan.none.creditFor(total), total);
      expect(PaymentPlan.none.problemFor(total), isNull);
    });

    test('paying exactly the total leaves no credit', () {
      final plan = PaymentPlan([line('cash', 1000), line('card', 515)]);
      expect(plan.creditFor(inr(1515)), inr(0));
      expect(plan.problemFor(inr(1515)), isNull);
    });

    test('one minor unit more than the total is refused', () {
      final plan = PaymentPlan([line('cash', 1000), line('card', 516)]);
      expect(plan.problemFor(inr(1515)), isNotNull);
    });

    test('zero, negative, duplicate and blank lines are refused', () {
      final total = inr(10000);
      expect(PaymentPlan([line('cash', 0)]).problemFor(total), isNotNull);
      expect(PaymentPlan([line('cash', -1)]).problemFor(total), isNotNull);
      expect(
        PaymentPlan([line('cash', 100), line('cash', 200)]).problemFor(total),
        isNotNull,
      );
      expect(PaymentPlan([line('  ', 100)]).problemFor(total), isNotNull);
    });

    test('another currency is refused', () {
      final usd = PaymentPlan([
        PaymentPlanLine(
          methodId: 'cash',
          amount: Money.fromMinor(
            100,
            currencyCode: 'USD',
            decimalPlaces: 2,
          ),
        ),
      ]);
      expect(usd.problemFor(inr(10000)), isNotNull);
    });
  });
}
