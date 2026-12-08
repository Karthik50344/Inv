import 'package:flutter_test/flutter_test.dart';
import 'package:inventrix/core/errors/failure.dart';
import 'package:inventrix/core/result/result.dart';
import 'package:inventrix/features/taxation/domain/entities/tax_calculation.dart';
import 'package:inventrix/features/taxation/domain/entities/tax_configuration.dart';
import 'package:inventrix/features/taxation/domain/entities/tax_context.dart';
import 'package:inventrix/features/taxation/domain/entities/tax_types.dart';
import 'package:inventrix/features/taxation/domain/repositories/tax_repository.dart';
import 'package:inventrix/features/taxation/domain/services/tax_line_service.dart';
import 'package:inventrix/shared/domain/value_objects/discount.dart';
import 'package:inventrix/shared/domain/value_objects/quantity.dart';

import 'tax_test_fixtures.dart';

/// Whether a sale or purchase is taxed as within the business state (two
/// local components) or to/from another state (one inter-state component).
/// The rates are made-up test numbers.
class _Repo implements TaxRepository {
  _Repo(this.configuration, this.context);
  final TaxConfiguration configuration;
  final TaxContext? context;

  @override
  Future<Result<TaxConfiguration>> loadConfiguration() async =>
      Result.success(configuration);

  @override
  Future<Result<TaxContext?>> loadContext() async => Result.success(context);
}

void main() {
  final cfg = config(
    rules: [
      rule('local', relation: SupplyRelation.intra),
      rule('inter', relation: SupplyRelation.inter),
    ],
    components: [
      component('cgst', 'local', name: 'CGST', rate: 900),
      component('sgst', 'local', name: 'SGST', rate: 900, order: 2),
      component('igst', 'inter', name: 'IGST', rate: 1800),
    ],
  );

  TaxContext ctx({String? state = 'Karnataka', String? legacyRegion}) =>
      TaxContext(
        taxProfileId: kProfile,
        sellerLocation: TaxLocation(
          countryCode: 'IN',
          regionCode: legacyRegion,
        ),
        sellerState: state,
      );

  Future<Result<TaxedLine?>> run(
    TaxContext context, {
    TaxTransactionType type = TaxTransactionType.sale,
    String? other,
  }) => TaxLineService(repository: _Repo(cfg, context)).calculate(
    productTaxCategoryId: kCategory,
    productTaxOverrideId: null,
    type: type,
    date: kJune2026,
    unitPrice: inr(10000),
    quantity: Quantity.fromUnits(1),
    priceIncludesTax: false,
    discount: const Discount.none(),
    counterpartyState: other,
  );

  Future<String> name(
    TaxContext context, {
    TaxTransactionType type = TaxTransactionType.sale,
    String? other,
  }) async =>
      (await run(context, type: type, other: other)).valueOrNull!.taxName;

  group('sales', () {
    test('a customer in the same state is taxed locally', () async {
      expect(await name(ctx(), other: 'Karnataka'), 'CGST + SGST');
    });

    test('a customer in another state is taxed inter-state', () async {
      expect(await name(ctx(), other: 'Maharashtra'), 'IGST');
    });

    test('state names and codes are compared as the same state', () async {
      expect(await name(ctx(), other: 'KA'), 'CGST + SGST');
      expect(await name(ctx(), other: '  karnataka '), 'CGST + SGST');
      expect(await name(ctx(state: 'KA'), other: 'Karnataka'), 'CGST + SGST');
      expect(await name(ctx(state: 'ka'), other: 'MH'), 'IGST');
    });

    test(
      'no customer state, or a walk-in sale, counts as the business state',
      () async {
        expect(await name(ctx()), 'CGST + SGST');
        expect(await name(ctx(), other: ''), 'CGST + SGST');
        expect(await name(ctx(), other: '   '), 'CGST + SGST');
      },
    );

    test(
      'the tax amount is the same either way here, only the split differs',
      () async {
        final local = (await run(ctx(), other: 'KA')).valueOrNull!;
        final inter = (await run(ctx(), other: 'MH')).valueOrNull!;
        expect(local.amounts.tax, inr(1800));
        expect(inter.amounts.tax, inr(1800));
        expect(local.snapshot.supplyRelation, 'intra');
        expect(inter.snapshot.supplyRelation, 'inter');
      },
    );

    test('a sales return follows the customer state like a sale', () async {
      expect(
        await name(ctx(), type: TaxTransactionType.salesReturn, other: 'MH'),
        'IGST',
      );
      expect(
        await name(ctx(), type: TaxTransactionType.salesReturn, other: 'KA'),
        'CGST + SGST',
      );
    });
  });

  group('purchases', () {
    test('a supplier in the same state is local', () async {
      expect(
        await name(
          ctx(),
          type: TaxTransactionType.purchase,
          other: 'karnataka',
        ),
        'CGST + SGST',
      );
    });

    test('a supplier in another state is inter-state', () async {
      expect(
        await name(
          ctx(),
          type: TaxTransactionType.purchase,
          other: 'Tamil Nadu',
        ),
        'IGST',
      );
    });

    test('a supplier without a state counts as the business state', () async {
      expect(
        await name(ctx(), type: TaxTransactionType.purchase),
        'CGST + SGST',
      );
    });

    test('a purchase return follows the supplier state', () async {
      expect(
        await name(ctx(), type: TaxTransactionType.purchaseReturn, other: 'TN'),
        'IGST',
      );
    });
  });

  group('the business state', () {
    test(
      'an older tax preference region is still used when no state is set',
      () async {
        final legacy = ctx(state: null, legacyRegion: 'KA');
        expect(await name(legacy, other: 'KA'), 'CGST + SGST');
        expect(await name(legacy, other: 'MH'), 'IGST');
      },
    );

    test('the business profile state wins over the older preference', () async {
      final both = ctx(state: 'Maharashtra', legacyRegion: 'KA');
      expect(await name(both, other: 'KA'), 'IGST');
      expect(await name(both, other: 'MH'), 'CGST + SGST');
    });

    test('a blank profile state falls back to the older preference', () async {
      expect(
        await name(
          ctx(state: '  ', legacyRegion: 'KA'),
          other: 'KA',
        ),
        'CGST + SGST',
      );
    });

    test('without any business state, India GST asks for it', () async {
      final r = await run(ctx(state: null), other: 'KA');
      final failure = r.failureOrNull;
      expect(failure, isA<ValidationFailure>());
      expect(failure!.userMessage, contains('Business profile'));
    });
  });
}
