import 'package:flutter_test/flutter_test.dart';
import 'package:inventrix/features/credit/domain/entities/effective_credit_limit.dart';
import 'package:inventrix/features/credit/domain/services/credit_limit_resolver.dart';
import 'package:inventrix/features/payments/domain/entities/party_type.dart';
import 'package:inventrix/shared/domain/value_objects/money.dart';

import '../../support/credit_fakes.dart';

Money inr(int major) =>
    Money.fromMinor(major * 100, currencyCode: 'INR', decimalPlaces: 2);

void main() {
  late FakeCreditRepository credits;
  late FakeCreditDefaultsRepository defaults;
  late CreditLimitResolver resolver;

  setUp(() {
    credits = FakeCreditRepository();
    defaults = FakeCreditDefaultsRepository();
    resolver = CreditLimitResolver(credits: credits, defaults: defaults);
  });

  Future<EffectiveCreditLimit> resolve(
    PartyType type, [
    String id = 'p1',
  ]) async => (await resolver.resolve(type, id)).valueOrNull!;

  test('no limit anywhere means no limit', () async {
    final r = await resolve(PartyType.customer);
    expect(r.limit, isNull);
    expect(r.source, CreditLimitSource.none);
    expect(r.isLimited, isFalse);
  });

  test('the default applies when the party has none of its own', () async {
    defaults.defaults[PartyType.customer] = inr(500);
    final r = await resolve(PartyType.customer);
    expect(r.limit, inr(500));
    expect(r.source, CreditLimitSource.defaultLimit);
  });

  test('an own limit wins over the default, even a zero one', () async {
    defaults.defaults[PartyType.customer] = inr(500);
    await credits.setLimit(PartyType.customer, 'p1', inr(100));
    expect((await resolve(PartyType.customer)).limit, inr(100));
    await credits.setLimit(PartyType.customer, 'p1', inr(0));
    final r = await resolve(PartyType.customer);
    expect(r.limit, inr(0));
    expect(r.source, CreditLimitSource.own);
  });

  test('unlimited wins over the default', () async {
    defaults.defaults[PartyType.customer] = inr(500);
    await credits.setUnlimited(PartyType.customer, 'p1');
    final r = await resolve(PartyType.customer);
    expect(r.limit, isNull);
    expect(r.source, CreditLimitSource.unlimited);
  });

  test(
    'setting an own limit ends unlimited, and unlimited ends the limit',
    () async {
      await credits.setUnlimited(PartyType.customer, 'p1');
      await credits.setLimit(PartyType.customer, 'p1', inr(50));
      expect((await resolve(PartyType.customer)).source, CreditLimitSource.own);
      await credits.setUnlimited(PartyType.customer, 'p1');
      expect(
        (await resolve(PartyType.customer)).source,
        CreditLimitSource.unlimited,
      );
      await credits.setLimit(PartyType.customer, 'p1', null);
      defaults.defaults[PartyType.customer] = inr(9);
      expect(
        (await resolve(PartyType.customer)).source,
        CreditLimitSource.defaultLimit,
      );
    },
  );

  test('customers and suppliers have separate defaults', () async {
    defaults.defaults[PartyType.customer] = inr(500);
    defaults.defaults[PartyType.supplier] = inr(900);
    expect((await resolve(PartyType.customer)).limit, inr(500));
    expect((await resolve(PartyType.supplier)).limit, inr(900));
    defaults.defaults[PartyType.supplier] = null;
    expect((await resolve(PartyType.supplier)).source, CreditLimitSource.none);
    expect((await resolve(PartyType.customer)).limit, inr(500));
  });

  test(
    'a customer and a supplier with the same id do not share a limit',
    () async {
      await credits.setLimit(PartyType.customer, 'x', inr(10));
      expect(
        (await resolve(PartyType.supplier, 'x')).source,
        CreditLimitSource.none,
      );
    },
  );
}
