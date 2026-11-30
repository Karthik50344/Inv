import 'package:flutter_test/flutter_test.dart';
import 'package:inventrix/features/credit/domain/entities/credit_check.dart';
import 'package:inventrix/features/credit/domain/services/credit_limit_guard.dart';
import 'package:inventrix/features/credit/domain/services/credit_limit_resolver.dart';
import 'package:inventrix/features/payments/domain/entities/party_type.dart';
import 'package:inventrix/features/payments/domain/services/party_directory.dart';
import 'package:inventrix/features/payments/presentation/bloc/payment_form_cubit.dart';

import '../../support/credit_fakes.dart';
import '../../support/payment_fakes.dart';

/// The credit limit is reported when a payment is entered and recorded, not
/// when a sale or purchase is posted: a sale of 5,250 with 250 paid leaves
/// 5,000 owed, which is over a limit of 2,000.
void main() {
  late PaymentFixture f;
  late FakeCreditRepository credits;
  late FakeCreditDefaultsRepository defaults;

  setUp(() {
    f = PaymentFixture();
    credits = FakeCreditRepository();
    defaults = FakeCreditDefaultsRepository();
  });

  PaymentFormCubit form({bool withGuard = true}) => PaymentFormCubit(
    parties: PartyDirectory(customers: f.customers, suppliers: f.suppliers),
    methods: f.methods,
    openInvoices: f.open,
    recordPayment: f.record,
    settings: f.settings,
    ids: f.ids,
    clock: f.clock,
    credit: withGuard
        ? DefaultCreditLimitGuard(
            balances: f.balances,
            limits: CreditLimitResolver(credits: credits, defaults: defaults),
          )
        : null,
  );

  Future<PaymentFormCubit> customerForm() async {
    final c = form();
    await c.load(type: PartyType.customer, partyId: 'c1');
    return c;
  }

  Future<void> typed(PaymentFormCubit c, String amount) async {
    c.setAmount(amount);
    await pumpEventQueue();
  }

  group('while the payment is entered', () {
    test('warns when what is still owed is over the limit', () async {
      f.addSale('i1', '5250');
      await credits.setLimit(PartyType.customer, 'c1', f.money('2000'));
      final c = await customerForm();
      await typed(c, '250');
      final check = c.state.creditCheck!;
      expect(check.status, CreditStatus.exceeded);
      expect(check.projected, f.money('5000'));
      expect(check.overBy, f.money('3000'));
      await c.close();
    });

    test('no warning once the payment brings it within the limit', () async {
      f.addSale('i1', '5250');
      await credits.setLimit(PartyType.customer, 'c1', f.money('2000'));
      final c = await customerForm();
      await typed(c, '4000'); // 1,250 left: 62 % of the limit
      expect(c.state.creditCheck, isNull);
      await c.close();
    });

    test('warns when close to the limit', () async {
      f.addSale('i1', '5250');
      await credits.setLimit(PartyType.customer, 'c1', f.money('2000'));
      final c = await customerForm();
      await typed(c, '3500'); // 1,750 left: 87 % of the limit
      expect(c.state.creditCheck!.status, CreditStatus.warning);
      await c.close();
    });

    test('follows the amount typed', () async {
      f.addSale('i1', '5250');
      await credits.setLimit(PartyType.customer, 'c1', f.money('2000'));
      final c = await customerForm();
      await typed(c, '250');
      expect(c.state.creditCheck, isNotNull);
      await typed(c, '4000');
      expect(c.state.creditCheck, isNull);
      await typed(c, '300');
      expect(c.state.creditCheck!.projected, f.money('4950'));
      await c.close();
    });

    test('the default limit applies when the customer has none', () async {
      f.addSale('i1', '5250');
      defaults.defaults[PartyType.customer] = f.money('2000');
      final c = await customerForm();
      await typed(c, '250');
      expect(c.state.creditCheck!.status, CreditStatus.exceeded);
      await c.close();
    });

    test('no limit means no warning', () async {
      f.addSale('i1', '5250');
      final c = await customerForm();
      await typed(c, '250');
      expect(c.state.creditCheck, isNull);
      await c.close();
    });

    test('unlimited means no warning even with a default', () async {
      f.addSale('i1', '5250');
      defaults.defaults[PartyType.customer] = f.money('2000');
      await credits.setUnlimited(PartyType.customer, 'c1');
      final c = await customerForm();
      await typed(c, '250');
      expect(c.state.creditCheck, isNull);
      await c.close();
    });

    test('a supplier is checked against what we owe them', () async {
      f.addPurchase('p1', '5250');
      await credits.setLimit(PartyType.supplier, 's1', f.money('2000'));
      final c = form();
      await c.load(type: PartyType.supplier, partyId: 's1');
      await typed(c, '250');
      final check = c.state.creditCheck!;
      expect(check.partyType, PartyType.supplier);
      expect(check.status, CreditStatus.exceeded);
      expect(check.projected, f.money('5000'));
      await c.close();
    });

    test('without a guard there is no warning', () async {
      f.addSale('i1', '5250');
      await credits.setLimit(PartyType.customer, 'c1', f.money('2000'));
      final c = form(withGuard: false);
      await c.load(type: PartyType.customer, partyId: 'c1');
      await typed(c, '250');
      expect(c.state.creditCheck, isNull);
      await c.close();
    });

    test('typing keeps a validation message that is showing', () async {
      f.addSale('i1', '5250');
      await credits.setLimit(PartyType.customer, 'c1', f.money('2000'));
      final c = await customerForm();
      await c.submit(); // no amount: field error
      expect(c.state.fieldErrors['amount'], isNotNull);
      c.setReference('R1');
      await pumpEventQueue();
      expect(c.state.fieldErrors['amount'], isNotNull);
      await c.close();
    });
  });

  group('after the payment is recorded', () {
    test('it is saved, never blocked, and says what is still owed', () async {
      f.addSale('i1', '5250');
      await credits.setLimit(PartyType.customer, 'c1', f.money('2000'));
      final c = await customerForm();
      await typed(c, '250');
      await c.submit();
      expect(c.state.status, PaymentFormStatus.saved);
      expect(c.state.saved, isNotNull);
      final note = c.state.creditNote!;
      expect(note, contains('still owes'));
      expect(note, contains('over the credit limit'));
      await c.close();
    });

    test('no note when what is left is within the limit', () async {
      f.addSale('i1', '5250');
      await credits.setLimit(PartyType.customer, 'c1', f.money('2000'));
      final c = await customerForm();
      await typed(c, '4000');
      await c.submit();
      expect(c.state.status, PaymentFormStatus.saved);
      expect(c.state.creditNote, isNull);
      await c.close();
    });

    test('a supplier note says we still owe them', () async {
      f.addPurchase('p1', '5250');
      await credits.setLimit(PartyType.supplier, 's1', f.money('2000'));
      final c = form();
      await c.load(type: PartyType.supplier, partyId: 's1');
      await typed(c, '250');
      await c.submit();
      expect(c.state.creditNote, contains('We still owe'));
      await c.close();
    });

    test('no note without a limit', () async {
      f.addSale('i1', '5250');
      final c = await customerForm();
      await typed(c, '250');
      await c.submit();
      expect(c.state.status, PaymentFormStatus.saved);
      expect(c.state.creditNote, isNull);
      await c.close();
    });
  });
}
