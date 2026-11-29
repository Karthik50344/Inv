import 'package:flutter_test/flutter_test.dart';
import 'package:inventrix/core/errors/failure.dart';
import 'package:inventrix/features/customers/domain/entities/customer.dart';
import 'package:inventrix/features/customers/domain/usecases/archive_customer.dart';
import 'package:inventrix/features/customers/domain/usecases/ensure_walk_in_customer.dart';
import 'package:inventrix/features/customers/domain/usecases/update_customer.dart';
import 'package:inventrix/shared/domain/services/party_validation.dart';
import 'package:inventrix/shared/domain/value_objects/money.dart';

import '../../support/fakes.dart';

Money inr(int minor) =>
    Money.fromMinor(minor, currencyCode: 'INR', decimalPlaces: 2);

void main() {
  late FakeCustomerRepository customers;
  late FakeClock clock;
  late EnsureWalkInCustomer ensure;

  setUp(() {
    customers = FakeCustomerRepository();
    clock = FakeClock();
    ensure = EnsureWalkInCustomer(
      customers: customers,
      settings: FakeSettingsRepository(),
      clock: clock,
    );
  });

  test('the walk-in customer has a fixed id and is recognised', () {
    expect(Customer.walkInId, 'sys-walk-in');
    final c = Customer(
      id: Customer.walkInId,
      name: Customer.walkInName,
      openingBalance: inr(0),
      createdAt: clock.now(),
      updatedAt: clock.now(),
    );
    expect(c.isWalkIn, isTrue);
    expect(
      Customer(
        id: 'c1',
        name: Customer.walkInName,
        openingBalance: inr(0),
        createdAt: clock.now(),
        updatedAt: clock.now(),
      ).isWalkIn,
      isFalse,
    );
  });

  group('EnsureWalkInCustomer', () {
    test('creates it when missing, with no personal details', () async {
      final c = (await ensure()).valueOrNull!;
      expect(c.id, Customer.walkInId);
      expect(c.name, 'Walk-in Customer');
      expect(c.phone, isNull);
      expect(c.email, isNull);
      expect(c.address, isNull);
      expect(c.taxId, isNull);
      expect(c.openingBalance.isZero, isTrue);
      expect(customers.items.length, 1);
    });

    test('calling it again creates no second customer', () async {
      await ensure();
      await ensure();
      await ensure();
      expect(customers.items.length, 1);
    });

    test('leaves other customers untouched', () async {
      final other = Customer(
        id: 'c1',
        name: 'Walk-in Customer', // same name, different customer
        openingBalance: inr(500),
        createdAt: clock.now(),
        updatedAt: clock.now(),
      );
      customers.items['c1'] = other;
      await ensure();
      expect(customers.items['c1'], other);
      expect(customers.items.length, 2);
    });

    test('returns an existing one as it is', () async {
      final first = (await ensure()).valueOrNull!;
      clock.advance(const Duration(days: 3));
      final second = (await ensure()).valueOrNull!;
      expect(second, first);
    });
  });

  group('protection', () {
    setUp(() async => ensure());

    test('it cannot be archived', () async {
      final r = await ArchiveCustomer(
        repository: customers,
        clock: clock,
      )(Customer.walkInId);
      expect(r.failureOrNull, isA<ValidationFailure>());
      expect(customers.items[Customer.walkInId]!.isArchived, isFalse);
    });

    test('it cannot be edited', () async {
      final r = await UpdateCustomer(
        repository: customers,
        settings: FakeSettingsRepository(),
        clock: clock,
      )(Customer.walkInId, const PartyDraft(name: 'Renamed'));
      expect(r.failureOrNull, isA<ValidationFailure>());
      expect(customers.items[Customer.walkInId]!.name, Customer.walkInName);
    });

    test('registered customers can still be archived', () async {
      customers.items['c1'] = Customer(
        id: 'c1',
        name: 'Asha',
        openingBalance: inr(0),
        createdAt: clock.now(),
        updatedAt: clock.now(),
      );
      final r = await ArchiveCustomer(
        repository: customers,
        clock: clock,
      )('c1');
      expect(r.isSuccess, isTrue);
      expect(customers.items['c1']!.isArchived, isTrue);
    });
  });
}
