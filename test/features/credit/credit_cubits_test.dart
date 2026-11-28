import 'package:flutter_test/flutter_test.dart';
import 'package:inventrix/core/errors/failure.dart';
import 'package:inventrix/core/result/result.dart';
import 'package:inventrix/features/credit/domain/entities/credit_check.dart';
import 'package:inventrix/features/credit/domain/entities/credit_override.dart';
import 'package:inventrix/features/credit/domain/services/credit_limit_guard.dart';
import 'package:inventrix/features/payments/domain/entities/party_type.dart';
import 'package:inventrix/features/products/presentation/bloc/product_detail_cubit.dart';
import 'package:inventrix/features/sales/domain/entities/sales_input.dart';
import 'package:inventrix/features/sales/presentation/bloc/sales_detail_cubit.dart';
import 'package:inventrix/shared/domain/enums/document_status.dart';
import 'package:inventrix/shared/domain/value_objects/money.dart';

import '../../support/sales_fakes.dart';

Money inr(int minor) =>
    Money.fromMinor(minor, currencyCode: 'INR', decimalPlaces: 2);

/// A guard for a customer at 90 % of a 1 000.00 limit: previews as a warning
/// for a small document and blocks posting unless overridden.
class _LimitedGuard implements CreditLimitGuard {
  CreditOverrideRequest? usedOverride;
  CreditStatus previewStatus = CreditStatus.warning;

  CreditCheck _check(Money increase, CreditStatus status) => CreditCheck(
    partyType: PartyType.customer,
    partyId: 'c1',
    partyName: 'Acme',
    limit: inr(100000),
    balance: inr(90000),
    increase: increase,
    status: status,
  );

  @override
  Future<Result<CreditCheck>> preview({
    required PartyType type,
    required String partyId,
    required Money increase,
  }) async => Result.success(_check(increase, previewStatus));

  @override
  Future<CreditCheck> enforce({
    required PartyType type,
    required String partyId,
    required Money increase,
    required String documentType,
    required String documentId,
    CreditOverrideRequest? override,
  }) async {
    if (override == null) {
      throw FailureException(
        CreditLimitExceededFailure(
          'Acme would owe more than the limit.',
          partyIsCustomer: true,
          partyName: 'Acme',
          currencyCode: 'INR',
          decimalPlaces: 2,
          limitMinor: 100000,
          balanceMinor: 90000,
          increaseMinor: increase.minorUnits,
        ),
      );
    }
    usedOverride = override;
    return _check(increase, CreditStatus.exceeded);
  }
}

void main() {
  late SalesFixture f;
  late _LimitedGuard guard;
  late String productId;

  setUp(() async {
    guard = _LimitedGuard();
    f = SalesFixture(credit: guard);
    productId = (await f.addProduct(selling: '10')).id;
    await f.stockUp(productId, '1000');
  });

  SalesDetailCubit build({bool withGuard = true}) => SalesDetailCubit(
    sales: f.sales,
    settings: f.settings,
    transition: f.transition,
    post: f.post,
    voidSale: f.voidSale,
    shareInvoice: f.shareInvoice,
    credit: withGuard ? guard : null,
  );

  Future<String> draft() async => (await f.draft([
    SalesLineInput(productId: productId, quantity: '3'),
  ])).id;

  group('SalesDetailCubit credit limit', () {
    test('a draft shows the credit warning before posting', () async {
      final cubit = build();
      await cubit.load(await draft());
      expect(cubit.state.credit!.status, CreditStatus.warning);
      expect(cubit.state.credit!.increase, inr(3000));
      await cubit.close();
    });

    test('without a guard there is no preview', () async {
      final cubit = build(withGuard: false);
      await cubit.load(await draft());
      expect(cubit.state.credit, isNull);
      await cubit.close();
    });

    test('a walk-in sale has no preview', () async {
      final walkIn = await f.draft([
        SalesLineInput(productId: productId, quantity: '1'),
      ], customerId: null);
      final cubit = build();
      await cubit.load(walkIn.id);
      expect(cubit.state.credit, isNull);
      await cubit.close();
    });

    test('a blocked post offers an override and keeps the draft', () async {
      final cubit = build();
      await cubit.load(await draft());
      await cubit.post();
      expect(cubit.state.creditBlock, isA<CreditLimitExceededFailure>());
      expect(cubit.state.message, isNull);
      expect(cubit.state.invoice!.status, DocumentStatus.draft);
      expect(cubit.state.busy, isFalse);
      await cubit.close();
    });

    test('posting with an override succeeds and clears the warning', () async {
      final cubit = build();
      await cubit.load(await draft());
      await cubit.post();
      const request = CreditOverrideRequest(reason: 'Pays on Friday');
      await cubit.post(creditOverride: request);
      expect(cubit.state.invoice!.status, DocumentStatus.posted);
      expect(cubit.state.creditBlock, isNull);
      expect(cubit.state.credit, isNull);
      expect(guard.usedOverride, request);
      expect(cubit.state.message, 'Posted. Stock has been reduced.');
      await cubit.close();
    });

    test('other failures still show as a message, not an override', () async {
      final cubit = build();
      final id = await draft();
      await cubit.load(id);
      f.products.items[productId] = f.products.items[productId]!.archived(
        f.clock.now(),
      );
      await cubit.post(
        creditOverride: const CreditOverrideRequest(reason: 'whatever'),
      );
      expect(cubit.state.creditBlock, isNull);
      expect(cubit.state.message, contains('archived'));
      await cubit.close();
    });

    test('DetailStatus is loaded after the preview', () async {
      final cubit = build();
      await cubit.load(await draft());
      expect(cubit.state.status, DetailStatus.loaded);
      await cubit.close();
    });
  });
}
