import 'package:flutter_test/flutter_test.dart';
import 'package:inventrix/features/customers/domain/entities/customer.dart';
import 'package:inventrix/features/customers/domain/usecases/ensure_walk_in_customer.dart';
import 'package:inventrix/features/sales/presentation/bloc/sales_form_cubit.dart';
import 'package:inventrix/shared/domain/value_objects/money.dart';

import '../../support/sales_fakes.dart';

Money inr(int minor) =>
    Money.fromMinor(minor, currencyCode: 'INR', decimalPlaces: 2);

void main() {
  late SalesFixture f;

  setUp(() => f = SalesFixture());

  SalesFormCubit build({bool withWalkIn = true}) => SalesFormCubit(
    sales: f.sales,
    customers: f.customers,
    products: f.products,
    units: f.units,
    settings: f.settings,
    lineBuilder: f.lineBuilder,
    stockCheck: f.stockCheck,
    saveDraft: f.saveDraft,
    ensureWalkIn: withWalkIn
        ? EnsureWalkInCustomer(
            customers: f.customers,
            settings: f.settings,
            clock: f.clock,
          )
        : null,
  );

  void addCustomer(String id, String name) {
    f.customers.items[id] = Customer(
      id: id,
      name: name,
      openingBalance: inr(0),
      createdAt: f.clock.now(),
      updatedAt: f.clock.now(),
    );
  }

  test('a new sale starts as a counter sale to the walk-in customer', () async {
    final cubit = build();
    await cubit.load();
    expect(cubit.state.customerId, Customer.walkInId);
    expect(cubit.state.isWalkIn, isTrue);
    expect(f.customers.items.keys, contains(Customer.walkInId));
    await cubit.close();
  });

  test('the registered list leaves the walk-in customer out', () async {
    addCustomer('c9', 'Beta Stores');
    final cubit = build();
    await cubit.load();
    expect(
      cubit.state.registeredCustomers.map((c) => c.id),
      isNot(contains(Customer.walkInId)),
    );
    expect(cubit.state.registeredCustomers.map((c) => c.id), contains('c9'));
    await cubit.close();
  });

  test('switching between walk-in and a registered customer', () async {
    addCustomer('c9', 'Beta Stores');
    final cubit = build();
    await cubit.load();
    cubit.chooseRegistered();
    expect(cubit.state.isWalkIn, isFalse);
    expect(cubit.state.customerId, isNotNull);
    expect(cubit.state.customerId, isNot(Customer.walkInId));
    cubit.chooseWalkIn();
    expect(cubit.state.customerId, Customer.walkInId);
    await cubit.close();
  });

  test('choosing a registered customer does nothing without any', () async {
    f.customers.items.clear();
    final cubit = build();
    await cubit.load();
    cubit.chooseRegistered();
    expect(cubit.state.isWalkIn, isTrue);
    await cubit.close();
  });

  test('without the walk-in customer the sale has no customer id', () async {
    f.customers.items.clear();
    final cubit = build(withWalkIn: false);
    await cubit.load();
    expect(cubit.state.customerId, isNull);
    expect(cubit.state.isWalkIn, isTrue);
    await cubit.close();
  });
}
