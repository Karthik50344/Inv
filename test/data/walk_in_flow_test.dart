import '../core/database/database_test_helpers.dart';
import '../support/fakes.dart';
import 'data_test_support.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:inventrix/core/database/drift_transaction_runner.dart';
import 'package:inventrix/core/errors/failure.dart';
import 'package:inventrix/features/credit/data/repositories/drift_credit_defaults_repository.dart';
import 'package:inventrix/features/credit/data/repositories/drift_credit_repository.dart';
import 'package:inventrix/features/credit/domain/entities/credit_override.dart';
import 'package:inventrix/features/payments/domain/entities/payment_plan.dart';
import 'package:inventrix/features/payments/domain/services/payment_plan_recorder.dart';
import 'package:inventrix/features/sales/domain/usecases/post_sale_with_payments.dart';
import 'package:inventrix/features/credit/domain/services/credit_enforcer.dart';
import 'package:inventrix/features/credit/domain/services/credit_limit_resolver.dart';
import 'package:inventrix/features/customers/data/repositories/drift_customer_repository.dart';
import 'package:inventrix/features/customers/data/repositories/drift_walk_in_credit_policy.dart';
import 'package:inventrix/features/customers/domain/entities/customer.dart';
import 'package:inventrix/features/customers/domain/usecases/archive_customer.dart';
import 'package:inventrix/features/customers/domain/usecases/ensure_walk_in_customer.dart';
import 'package:inventrix/features/inventory/data/repositories/drift_inventory_repository.dart';
import 'package:inventrix/features/inventory/domain/services/stock_operation_support.dart';
import 'package:inventrix/features/inventory/domain/usecases/adjust_stock.dart';
import 'package:inventrix/features/payments/data/repositories/drift_payment_method_repository.dart';
import 'package:inventrix/features/payments/data/repositories/drift_payment_repository.dart';
import 'package:inventrix/features/payments/domain/entities/party_type.dart';
import 'package:inventrix/features/payments/domain/entities/payment_inputs.dart';
import 'package:inventrix/features/payments/domain/services/allocation_checker.dart';
import 'package:inventrix/features/payments/domain/services/invoice_ledger.dart';
import 'package:inventrix/features/payments/domain/services/party_directory.dart';
import 'package:inventrix/features/payments/domain/usecases/get_party_balance.dart';
import 'package:inventrix/features/payments/domain/usecases/record_payment.dart';
import 'package:inventrix/features/payments/domain/usecases/record_refund.dart';
import 'package:inventrix/features/purchases/data/repositories/drift_purchase_repository.dart';
import 'package:inventrix/features/returns/data/repositories/drift_return_repository.dart';
import 'package:inventrix/features/sales/data/repositories/drift_sales_repository.dart';
import 'package:inventrix/features/sales/domain/entities/sales_input.dart';
import 'package:inventrix/features/sales/domain/services/sales_line_builder.dart';
import 'package:inventrix/features/sales/domain/services/sales_stock_check.dart';
import 'package:inventrix/features/sales/domain/usecases/post_sale.dart';
import 'package:inventrix/features/sales/domain/usecases/post_walk_in_sale.dart';
import 'package:inventrix/features/sales/domain/usecases/save_sales_draft.dart';
import 'package:inventrix/features/suppliers/data/repositories/drift_supplier_repository.dart';
import 'package:inventrix/shared/data/drift_audit_log_repository.dart';
import 'package:inventrix/shared/data/drift_document_sequence_repository.dart';
import 'package:inventrix/shared/domain/enums/document_status.dart';
import 'package:inventrix/shared/domain/value_objects/money.dart';

/// The built-in walk-in customer on a real in-memory SQLite database.
/// (Written without a Flutter SDK: not yet executed.)
void main() {
  late DataHarness h;
  late DriftCustomerRepository customers;
  late DriftSalesRepository sales;
  late DriftWalkInCreditPolicy policy;
  late EnsureWalkInCustomer ensure;
  late SaveSalesDraft save;
  late PostWalkInSale postWalkIn;
  late PostSaleWithPayments postSplit;
  late RecordPayment record;
  late RecordRefund refund;
  late GetPartyBalance balances;
  late DriftCreditRepository credits;
  late DriftInventoryRepository inventory;
  var keys = 0;

  Money inr(String t) =>
      Money.tryParse(t, currencyCode: 'INR', decimalPlaces: 2)!;

  Future<int> count(String table, [String where = '1 = 1']) async =>
      (await h.db
              .customSelect('SELECT COUNT(*) AS c FROM $table WHERE $where')
              .getSingle())
          .read<int>('c');

  Future<String> draft({String? customer}) async {
    final r = await save(
      SalesDraftInput(
        customerId: customer,
        invoiceDate: DateTime.utc(2026, 1, 2),
        lines: [
          SalesLineInput(productId: 'p1', quantity: '3', unitPrice: '10'),
        ],
      ),
    );
    return r.valueOrNull!.id;
  }

  Future<String> onHand() async =>
      (await inventory.getBalance('p1')).valueOrNull!.quantityOnHand
          .toDecimalString();

  setUp(() async {
    h = DataHarness();
    await h.db.initialize();
    inventory = DriftInventoryRepository(h.db, h.settings, h.products);
    customers = DriftCustomerRepository(h.db, h.settings);
    sales = DriftSalesRepository(h.db, h.settings);
    final suppliers = DriftSupplierRepository(h.db, h.settings);
    final purchases = DriftPurchaseRepository(h.db, h.settings);
    final payments = DriftPaymentRepository(h.db);
    final methods = DriftPaymentMethodRepository(h.db);
    final audit = DriftAuditLogRepository(h.db);
    final tx = DriftTransactionRunner(h.db);
    final sequences = DriftDocumentSequenceRepository(h.db);
    final ids = SequentialIds();
    final clock = FakeClock();
    policy = DriftWalkInCreditPolicy(h.db);
    final parties = PartyDirectory(customers: customers, suppliers: suppliers);
    final returns = DriftReturnRepository(h.db);
    final ledger = InvoiceLedger(
      sales: sales,
      purchases: purchases,
      payments: payments,
      returns: returns,
    );
    ensure = EnsureWalkInCustomer(
      customers: customers,
      settings: h.settings,
      clock: clock,
    );
    save = SaveSalesDraft(
      sales: sales,
      customers: customers,
      lineBuilder: SalesLineBuilder(
        products: h.products,
        units: h.units,
        taxRates: h.taxRates,
      ),
      stockCheck: SalesStockCheck(inventory: inventory),
      settings: h.settings,
      audit: audit,
      transactions: tx,
      ids: ids,
      clock: clock,
    );
    credits = DriftCreditRepository(h.db, h.settings);
    final enforcer = CreditEnforcer(
      balances: GetPartyBalance(
        parties: parties,
        sales: sales,
        purchases: purchases,
        payments: payments,
        returns: returns,
        settings: h.settings,
      ),
      limits: CreditLimitResolver(
        credits: credits,
        defaults: DriftCreditDefaultsRepository(h.db, h.settings),
      ),
      credits: credits,
      audit: audit,
      ids: ids,
    );
    final post = PostSale(
      sales: sales,
      customers: customers,
      products: h.products,
      inventory: inventory,
      sequences: sequences,
      settings: h.settings,
      audit: audit,
      transactions: tx,
      ids: ids,
      clock: clock,
      credit: enforcer,
    );
    record = RecordPayment(
      payments: payments,
      methods: methods,
      parties: parties,
      allocations: AllocationChecker(ledger),
      settings: h.settings,
      sequences: sequences,
      audit: audit,
      transactions: tx,
      ids: ids,
      clock: clock,
    );
    refund = RecordRefund(
      payments: payments,
      methods: methods,
      sequences: sequences,
      audit: audit,
      transactions: tx,
      ids: ids,
      clock: clock,
    );
    postWalkIn = PostWalkInSale(
      sales: sales,
      post: post,
      recordPayment: record,
      policy: policy,
      transactions: tx,
      clock: clock,
    );
    postSplit = PostSaleWithPayments(
      sales: sales,
      post: post,
      recorder: PaymentPlanRecorder(recordPayment: record, clock: clock),
      transactions: tx,
      walkInPolicy: policy,
    );
    balances = GetPartyBalance(
      parties: parties,
      sales: sales,
      purchases: purchases,
      payments: payments,
      returns: returns,
      settings: h.settings,
    );
    await h.units.create(unit());
    await h.products.create(product());
    final adjust = AdjustStock(
      support: StockOperationSupport(
        products: h.products,
        units: h.units,
        settings: h.settings,
      ),
      inventory: inventory,
      audit: audit,
      transactions: tx,
      ids: ids,
      clock: clock,
    );
    await adjust(
      productId: 'p1',
      direction: StockAdjustmentDirection.stockIn,
      quantity: '100',
      reason: 'test stock',
      unitCost: '4',
    );
    await ensure();
  });
  tearDown(() => h.close());

  group('the built-in customer', () {
    test('exists once however often it is ensured', () async {
      await ensure();
      await ensure();
      expect(await count('customers', "id = 'sys-walk-in'"), 1);
      final c = (await customers.getById(Customer.walkInId)).valueOrNull!;
      expect(c.name, Customer.walkInName);
      expect(c.isWalkIn, isTrue);
      expect(c.openingBalance.isZero, isTrue);
    });

    test('never overwrites or merges existing customers', () async {
      await insertCustomer(h.db, 'c9'); // named "Customer c9"
      await h.db.customStatement(
        "UPDATE customers SET name = 'Walk-in Customer' WHERE id = 'c9'",
      );
      await ensure();
      expect(await count('customers'), 2);
      final other = (await customers.getById('c9')).valueOrNull!;
      expect(other.isWalkIn, isFalse);
      expect(other.name, 'Walk-in Customer');
    });

    test('cannot be deleted, renamed, archived or given a balance', () async {
      Future<Failure> attempt(String sql) =>
          failureOf(() => h.db.customStatement(sql));
      expect(
        await attempt("DELETE FROM customers WHERE id = 'sys-walk-in'"),
        isA<DatabaseFailure>(),
      );
      expect(
        await attempt(
          "UPDATE customers SET name = 'X' WHERE id = 'sys-walk-in'",
        ),
        isA<DatabaseFailure>(),
      );
      expect(
        await attempt(
          'UPDATE customers SET archived_at = 1 '
          "WHERE id = 'sys-walk-in'",
        ),
        isA<DatabaseFailure>(),
      );
      expect(
        await attempt(
          'UPDATE customers SET opening_balance_minor = 5 '
          "WHERE id = 'sys-walk-in'",
        ),
        isA<DatabaseFailure>(),
      );
      // The credit limit may still be configured.
      await h.db.customStatement(
        'UPDATE customers SET credit_limit_minor = 1000 '
        "WHERE id = 'sys-walk-in'",
      );
    });

    test('the archive use case refuses with a clear message', () async {
      final r = await ArchiveCustomer(
        repository: customers,
        clock: FakeClock(),
      )(Customer.walkInId);
      expect(r.failureOrNull, isA<ValidationFailure>());
      expect(
        (await customers.getById(Customer.walkInId)).valueOrNull!.isArchived,
        isFalse,
      );
    });

    test('cannot be deleted while transactions depend on it', () async {
      final id = await draft();
      await postWalkIn(id, paymentMethodId: 'pm-cash');
      expect(
        await failureOf(
          () => h.db.customStatement(
            "DELETE FROM customers WHERE id = 'sys-walk-in'",
          ),
        ),
        isA<DatabaseFailure>(),
      );
    });
  });

  group('counter sales', () {
    test('a draft without a customer goes to the walk-in customer', () async {
      final id = await draft();
      final invoice = (await sales.getById(id)).valueOrNull!;
      expect(invoice.customerId, Customer.walkInId);
      expect(invoice.customerName, Customer.walkInName);
    });

    test('posting records one payment and leaves nothing owed', () async {
      final id = await draft();
      final r = await postWalkIn(id, paymentMethodId: 'pm-cash');
      expect(r.isSuccess, isTrue, reason: '$r');
      final posted = r.valueOrNull!;
      expect(posted.status, DocumentStatus.posted);
      expect(await count('payments'), 1);
      expect(await count('payment_allocations'), 1);
      final b = (await balances(
        PartyType.customer,
        Customer.walkInId,
      )).valueOrNull!;
      expect(b.balance.isZero, isTrue);
      expect(await onHand(), '97');
    });

    test('other payment methods work too', () async {
      final id = await draft();
      expect(
        (await postWalkIn(id, paymentMethodId: 'pm-card')).isSuccess,
        isTrue,
      );
      final row = await h.db
          .customSelect('SELECT method_id FROM payments')
          .getSingle();
      expect(row.read<String>('method_id'), 'pm-card');
    });

    test('without credit permission a payment method is required', () async {
      final id = await draft();
      final r = await postWalkIn(id);
      expect(r.failureOrNull, isA<ValidationFailure>());
      expect(
        (await sales.getById(id)).valueOrNull!.status,
        DocumentStatus.draft,
      );
      expect(await count('payments'), 0);
      expect(await onHand(), '100');
    });

    test('with credit permission the total stays outstanding', () async {
      await policy.setCreditAllowed(true);
      final id = await draft();
      final posted = (await postWalkIn(id)).valueOrNull!;
      expect(await count('payments'), 0);
      final b = (await balances(
        PartyType.customer,
        Customer.walkInId,
      )).valueOrNull!;
      expect(b.balance, posted.totals.total);
    });

    test('a failing payment rolls the whole posting back', () async {
      final id = await draft();
      final r = await postWalkIn(id, paymentMethodId: 'pm-missing');
      expect(r.isFailure, isTrue);
      expect(
        (await sales.getById(id)).valueOrNull!.status,
        DocumentStatus.draft,
      );
      expect(await count('payments'), 0);
      expect(await onHand(), '100');
    });

    PaymentPlan split(List<(String, String)> parts) => PaymentPlan([
      for (final (method, amount) in parts)
        PaymentPlanLine(methodId: method, amount: inr(amount)),
    ]);

    test(
      'a counter sale can be split between methods and is settled',
      () async {
        final id = await draft(); // 30
        final r = await postSplit(
          id,
          plan: split([('pm-cash', '10'), ('pm-bank', '20')]),
        );
        expect(r.isSuccess, isTrue, reason: '$r');
        expect(await count('payments'), 2);
        final b = (await balances(
          PartyType.customer,
          Customer.walkInId,
        )).valueOrNull!;
        expect(b.balance, inr('0')); // fully settled, no advance
      },
    );

    test('a split that leaves a rest is refused while credit is off', () async {
      final id = await draft();
      final r = await postSplit(id, plan: split([('pm-cash', '10')]));
      expect(r.failureOrNull, isA<ValidationFailure>());
      expect(
        (await sales.getById(id)).valueOrNull!.status,
        DocumentStatus.draft,
      );
      expect(await count('payments'), 0);
    });

    test('with credit allowed the rest stays on the walk-in account, checked '
        'against its limit', () async {
      await policy.setCreditAllowed(true);
      await credits.setLimit(PartyType.customer, Customer.walkInId, inr('15'));
      final id = await draft(); // 30 total, 10 paid -> 20 credit > 15
      final refused = await postSplit(id, plan: split([('pm-cash', '10')]));
      expect(refused.failureOrNull, isA<CreditLimitExceededFailure>());
      final ok = await postSplit(
        id,
        plan: split([('pm-cash', '10')]),
        override: const CreditOverrideRequest(reason: 'Regular passer-by'),
      );
      expect(ok.isSuccess, isTrue, reason: '$ok');
      final b = (await balances(
        PartyType.customer,
        Customer.walkInId,
      )).valueOrNull!;
      expect(b.balance, inr('20'));
      expect(await count('credit_overrides'), 1);
    });

    test('a split larger than the total is refused', () async {
      final id = await draft();
      final r = await postSplit(
        id,
        plan: split([('pm-cash', '20'), ('pm-bank', '20')]),
      );
      expect(r.failureOrNull, isA<ValidationFailure>());
      expect(await count('payments'), 0);
    });

    test(
      'a paid counter sale is never blocked by a walk-in limit of zero',
      () async {
        await credits.setLimit(PartyType.customer, Customer.walkInId, inr('0'));
        final id = await draft();
        final r = await postWalkIn(id, paymentMethodId: 'pm-cash');
        expect(r.isSuccess, isTrue, reason: '$r');
        expect(await count('credit_overrides'), 0);
      },
    );

    test(
      'a walk-in credit sale is checked against the walk-in limit',
      () async {
        await policy.setCreditAllowed(true);
        await credits.setLimit(
          PartyType.customer,
          Customer.walkInId,
          inr('20'),
        );
        final id = await draft(); // 30 unpaid > 20
        final refused = await postWalkIn(id);
        expect(refused.failureOrNull, isA<CreditLimitExceededFailure>());
        expect(
          (await sales.getById(id)).valueOrNull!.status,
          DocumentStatus.draft,
        );
        expect(await count('credit_overrides'), 0);
        final approved = await postWalkIn(
          id,
          override: const CreditOverrideRequest(reason: 'Regular passer-by'),
        );
        expect(approved.isSuccess, isTrue, reason: '$approved');
        expect(await count('credit_overrides'), 1);
        final b = (await balances(
          PartyType.customer,
          Customer.walkInId,
        )).valueOrNull!;
        expect(b.balance, inr('30'));
      },
    );

    test('a walk-in credit sale within the limit needs no approval', () async {
      await policy.setCreditAllowed(true);
      await credits.setLimit(PartyType.customer, Customer.walkInId, inr('30'));
      final id = await draft(); // exactly at the limit
      expect((await postWalkIn(id)).isSuccess, isTrue);
      expect(await count('credit_overrides'), 0);
    });

    test('a sale to a registered customer is posted as before', () async {
      await customers.create(
        Customer(
          id: 'c1',
          name: 'Acme',
          openingBalance: inr('0'),
          createdAt: t0,
          updatedAt: t0,
        ),
      );
      final id = await draft(customer: 'c1');
      final posted = (await postWalkIn(id)).valueOrNull!;
      expect(await count('payments'), 0);
      expect(
        (await balances(PartyType.customer, 'c1')).valueOrNull!.balance,
        posted.totals.total,
      );
    });
  });

  group('no unidentified credit', () {
    test('a payment must settle invoices in full', () async {
      final r = await record(
        RecordPaymentInput(
          partyType: PartyType.customer,
          partyId: Customer.walkInId,
          methodId: 'pm-cash',
          amount: inr('50'),
          paymentDate: DateTime.utc(2026, 1, 3),
          idempotencyKey: 'adv-${++keys}',
        ),
      );
      expect(r.failureOrNull, isA<ValidationFailure>());
      expect(await count('payments'), 0);
    });

    test('money taken at the counter is refunded by a return', () async {
      final id = await draft();
      await postWalkIn(id, paymentMethodId: 'pm-cash');
      final paymentId =
          (await h.db.customSelect('SELECT id FROM payments').getSingle())
              .read<String>('id');
      final r = await refund(
        RecordRefundInput(
          paymentId: paymentId,
          amount: inr('10'),
          refundDate: DateTime.utc(2026, 1, 4),
          reason: 'Customer changed mind',
          idempotencyKey: 'rf-${++keys}',
        ),
      );
      expect(r.failureOrNull, isA<ValidationFailure>());
    });
  });
}
