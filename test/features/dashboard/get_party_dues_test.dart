import 'package:flutter_test/flutter_test.dart';
import 'package:inventrix/features/credit/domain/services/credit_limit_resolver.dart';
import 'package:inventrix/features/credit/domain/usecases/get_party_credit_summary.dart';
import 'package:inventrix/features/dashboard/domain/usecases/get_party_dues.dart';
import 'package:inventrix/features/payments/domain/entities/party_type.dart';
import 'package:inventrix/features/payments/domain/entities/payment_inputs.dart';
import 'package:inventrix/features/payments/domain/services/party_directory.dart';
import 'package:inventrix/shared/domain/enums/document_status.dart';

import '../../support/credit_fakes.dart';
import '../../support/payment_fakes.dart';

/// Today in the fixture clock is 2026-03-10.
final _past = DateTime.utc(2026, 3);
final _future = DateTime.utc(2026, 4, 20);

class _Fixture {
  _Fixture() {
    dues = GetPartyDues(
      parties: PartyDirectory(
        customers: pay.customers,
        suppliers: pay.suppliers,
      ),
      balances: pay.balances,
      ledger: pay.ledger,
      settings: pay.settings,
      clock: pay.clock,
    );
    final credits = FakeCreditRepository();
    credit = GetPartyCreditSummary(
      balances: pay.balances,
      ledger: pay.ledger,
      payments: pay.payments,
      credits: credits,
      limits: CreditLimitResolver(
        credits: credits,
        defaults: FakeCreditDefaultsRepository(),
      ),
      clock: pay.clock,
    );
  }

  final pay = PaymentFixture();
  late final GetPartyDues dues;
  late final GetPartyCreditSummary credit;
  int _keys = 0;

  /// Receipt from any customer (the fixture's `pay` is fixed to `c1`).
  Future<void> receive(
    String customerId,
    String amount, {
    Map<String, String> to = const {},
  }) async {
    final result = await pay.record(
      RecordPaymentInput(
        partyType: PartyType.customer,
        partyId: customerId,
        methodId: 'cash',
        amount: pay.money(amount),
        paymentDate: DateTime.utc(2026, 3, 10),
        idempotencyKey: 'dues-${++_keys}',
        allocations: [
          for (final e in to.entries)
            AllocationRequest(invoiceId: e.key, amount: pay.money(e.value)),
        ],
      ),
    );
    expect(result.isSuccess, isTrue, reason: '$result');
  }
}

void main() {
  late _Fixture f;
  setUp(() => f = _Fixture());

  group('suppliers (the reported bug)', () {
    test('a partly paid purchase still shows what is left to pay', () async {
      f.pay.addPurchase('P1', '2000', date: _past, dueDate: _past);
      f.pay.addPurchase('P2', '1000', dueDate: _future);
      expect(
        (await f.pay.pay(
          '500',
          type: PartyType.supplier,
          to: {'P1': '500'},
        )).isSuccess,
        isTrue,
      );

      final d = (await f.dues(PartyType.supplier)).getOrThrow();
      expect(d.outstanding, f.pay.money('2500'));
      expect(d.partyCount, 1);
      expect(d.openInvoiceCount, 2);
      expect(d.partlyPaidInvoiceCount, 1);
      expect(d.partlyPaidOutstanding, f.pay.money('1500'));
      expect(d.overdue, f.pay.money('1500'));
      expect(d.overdueInvoiceCount, 1);
    });

    test('paying the rest clears it on the next load', () async {
      f.pay.addPurchase('P1', '2000', date: _past, dueDate: _past);
      await f.pay.pay('500', type: PartyType.supplier, to: {'P1': '500'});
      await f.pay.pay('1500', type: PartyType.supplier, to: {'P1': '1500'});

      final d = (await f.dues(PartyType.supplier)).getOrThrow();
      expect(d.outstanding.isZero, isTrue);
      expect(d.openInvoiceCount, 0);
      expect(d.overdue.isZero, isTrue);
      expect(d.isEmpty, isTrue);
    });
  });

  group('customers', () {
    setUp(() {
      f.pay.addCustomer('c2', 'Beta Stores');
      f.pay.addCustomer('c3', 'Gamma Mart');
      // c1: one overdue partly paid invoice and one not yet due.
      f.pay.addSale('S1', '1000', date: _past, dueDate: _past);
      f.pay.addSale('S4', '200', dueDate: _future);
      // c2: fully paid.
      f.pay.addSale('S2', '500', customerId: 'c2', dueDate: _future);
      // c3: unpaid, no due date.
      f.pay.addSale('S3', '300', customerId: 'c3');
    });

    test('full, partial, unpaid and overdue invoices together', () async {
      await f.pay.pay('400', to: {'S1': '400'});
      await f.receive('c2', '500', to: {'S2': '500'});

      final d = (await f.dues(PartyType.customer)).getOrThrow();
      expect(d.outstanding, f.pay.money('1100')); // 600 + 200 + 300
      expect(d.partyCount, 2); // c2 is settled
      expect(d.openInvoiceCount, 3);
      expect(d.partlyPaidInvoiceCount, 1);
      expect(d.partlyPaidOutstanding, f.pay.money('600'));
      expect(d.overdue, f.pay.money('600'));
      expect(d.overdueInvoiceCount, 1);
      expect(d.advances.isZero, isTrue);
    });

    test('drafts and voided invoices are not owed', () async {
      f.pay.addSale('D1', '9999', status: DocumentStatus.draft);
      f.pay.addSale('V1', '8888', status: DocumentStatus.voided);
      final d = (await f.dues(PartyType.customer)).getOrThrow();
      expect(d.outstanding, f.pay.money('2000')); // 1000 + 200 + 500 + 300
    });

    test('an unallocated overpayment is an advance, not receivable', () async {
      await f.pay.pay('1500'); // c1 owes 1200 in total
      final d = (await f.dues(PartyType.customer)).getOrThrow();
      // c1 balance is -300 (advance); c2 owes 500, c3 owes 300.
      expect(d.outstanding, f.pay.money('800'));
      expect(d.advances, f.pay.money('300'));
    });

    test('matches the balance and credit card of every customer', () async {
      await f.pay.pay('400', to: {'S1': '400'});
      final d = (await f.dues(PartyType.customer)).getOrThrow();
      var owed = f.pay.money('0');
      var overdue = f.pay.money('0');
      for (final id in ['c1', 'c2', 'c3']) {
        final summary = (await f.credit(PartyType.customer, id)).getOrThrow();
        owed += summary.outstanding;
        overdue += summary.overdue;
      }
      expect(d.outstanding, owed);
      expect(d.overdue, overdue);
    });

    test('the next load reflects a new payment', () async {
      final before = (await f.dues(PartyType.customer)).getOrThrow();
      await f.pay.pay('1000', to: {'S1': '1000'});
      final after = (await f.dues(PartyType.customer)).getOrThrow();
      expect(before.outstanding - after.outstanding, f.pay.money('1000'));
      expect(after.overdue.isZero, isTrue);
    });
  });
}
