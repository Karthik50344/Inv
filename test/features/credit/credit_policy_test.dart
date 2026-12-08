import 'package:flutter_test/flutter_test.dart';
import 'package:inventrix/features/credit/domain/entities/credit_check.dart';
import 'package:inventrix/features/credit/domain/entities/credit_override.dart';
import 'package:inventrix/features/credit/domain/services/credit_policy.dart';
import 'package:inventrix/features/payments/domain/entities/party_type.dart';
import 'package:inventrix/shared/domain/value_objects/money.dart';

Money m(int minor) =>
    Money.fromMinor(minor, currencyCode: 'INR', decimalPlaces: 2);

CreditCheck check({int? limit, int balance = 0, int increase = 0}) =>
    CreditPolicy.evaluate(
      partyType: PartyType.customer,
      partyId: 'c1',
      partyName: 'Acme',
      limit: limit == null ? null : m(limit),
      balance: m(balance),
      increase: m(increase),
    );

void main() {
  group('CreditPolicy', () {
    test('no limit never blocks and has no available figure', () {
      final c = check(balance: 99999999, increase: 99999999);
      expect(c.status, CreditStatus.noLimit);
      expect(c.available, isNull);
      expect(c.availableAfter, isNull);
      expect(c.overBy, m(0));
    });

    test('boundaries: 79.99 %, 80 %, 100 %, one minor unit over', () {
      expect(check(limit: 10000, increase: 7999).status, CreditStatus.ok);
      expect(check(limit: 10000, increase: 8000).status, CreditStatus.warning);
      expect(check(limit: 10000, increase: 10000).status, CreditStatus.warning);
      final over = check(limit: 10000, increase: 10001);
      expect(over.status, CreditStatus.exceeded);
      expect(over.overBy, m(1));
    });

    test('the balance counts, an advance makes room', () {
      expect(
        check(limit: 10000, balance: 9000, increase: 1001).status,
        CreditStatus.exceeded,
      );
      final c = check(limit: 10000, balance: -5000, increase: 12000);
      expect(c.status, CreditStatus.ok); // projected 7000
      expect(c.available, m(15000));
      expect(c.availableAfter, m(3000));
    });

    test('limit zero means no credit', () {
      expect(check(limit: 0, increase: 1).status, CreditStatus.exceeded);
      expect(
        check(limit: 0, balance: -500, increase: 500).status,
        CreditStatus.ok,
      );
      expect(
        check(limit: 0, balance: -500, increase: 501).status,
        CreditStatus.exceeded,
      );
    });

    test('a document adding nothing is never blocked, even over limit', () {
      final c = check(limit: 1000, balance: 5000);
      expect(c.status, isNot(CreditStatus.exceeded));
      expect(c.available, m(0));
    });

    test('available is never negative and overBy reports the excess', () {
      final c = check(limit: 1000, balance: 3000, increase: 100);
      expect(c.available, m(0));
      expect(c.availableAfter, m(0));
      expect(c.overBy, m(2100));
    });

    test('works with large amounts without overflow or floats', () {
      final c = check(
        limit: 900000000000000,
        balance: 700000000000000,
        increase: 200000000000001,
      );
      expect(c.status, CreditStatus.exceeded);
      expect(c.overBy, m(1));
    });
  });

  group('CreditOverrideRequest', () {
    test('reasons are trimmed, collapsed and length checked', () {
      expect(
        const CreditOverrideRequest(reason: '  a   b  c ').cleanReason,
        'a b c',
      );
      expect(const CreditOverrideRequest(reason: 'abcd').isValid, isFalse);
      expect(const CreditOverrideRequest(reason: 'abcde').isValid, isTrue);
      expect(CreditOverrideRequest(reason: 'x' * 200).isValid, isTrue);
      expect(CreditOverrideRequest(reason: 'x' * 201).isValid, isFalse);
      expect(const CreditOverrideRequest(reason: '     ').isValid, isFalse);
    });
  });
}
