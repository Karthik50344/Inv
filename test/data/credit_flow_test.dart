import '../support/fakes.dart';
import 'data_test_support.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:inventrix/core/database/drift_transaction_runner.dart';
import 'package:inventrix/core/errors/failure.dart';
import 'package:inventrix/core/result/result.dart';
import 'package:inventrix/features/credit/data/repositories/drift_credit_defaults_repository.dart';
import 'package:inventrix/features/credit/domain/services/credit_limit_resolver.dart';
import 'package:inventrix/features/credit/domain/usecases/default_credit_limits.dart';
import 'package:inventrix/features/credit/domain/entities/effective_credit_limit.dart';
import 'package:inventrix/features/credit/data/repositories/drift_credit_repository.dart';
import 'package:inventrix/features/credit/domain/entities/credit_check.dart';
import 'package:inventrix/features/credit/data/repositories/drift_credit_report_repository.dart';
import 'package:inventrix/features/credit/domain/entities/credit_override.dart';
import 'package:inventrix/features/credit/domain/usecases/get_credit_exposure.dart';
import 'package:inventrix/features/credit/presentation/bloc/posting_terms_cubit.dart';
import 'package:inventrix/features/credit/domain/services/credit_enforcer.dart';
import 'package:inventrix/features/payments/domain/entities/payment_plan.dart';
import 'package:inventrix/features/payments/domain/services/payment_plan_recorder.dart';
import 'package:inventrix/features/purchases/domain/usecases/post_purchase_with_payments.dart';
import 'package:inventrix/features/sales/domain/usecases/post_sale_with_payments.dart';
import 'package:inventrix/features/credit/domain/services/credit_limit_guard.dart';
import 'package:inventrix/features/credit/domain/usecases/get_party_credit_summary.dart';
import 'package:inventrix/features/credit/domain/usecases/set_credit_limit.dart';
import 'package:inventrix/features/credit/presentation/bloc/party_credit_cubit.dart';
import 'package:inventrix/features/customers/data/repositories/drift_customer_repository.dart';
import 'package:inventrix/features/customers/domain/entities/customer.dart';
import 'package:inventrix/features/inventory/data/repositories/drift_inventory_repository.dart';
import 'package:inventrix/features/inventory/domain/services/stock_operation_support.dart';
import 'package:inventrix/features/inventory/domain/usecases/adjust_stock.dart';
import 'package:inventrix/features/payments/data/repositories/drift_payment_method_repository.dart';
import 'package:inventrix/features/payments/data/repositories/drift_payment_repository.dart';
import 'package:inventrix/features/payments/domain/entities/party_type.dart';
import 'package:inventrix/features/payments/domain/entities/payment_filter.dart';
import 'package:inventrix/features/payments/domain/entities/payment_inputs.dart';
import 'package:inventrix/features/payments/domain/services/allocation_checker.dart';
import 'package:inventrix/features/payments/domain/services/allocation_planner.dart';
import 'package:inventrix/features/payments/domain/services/invoice_ledger.dart';
import 'package:inventrix/features/payments/domain/services/party_directory.dart';
import 'package:inventrix/features/payments/domain/usecases/get_party_balance.dart';
import 'package:inventrix/features/payments/domain/usecases/record_payment.dart';
import 'package:inventrix/features/payments/domain/usecases/record_refund.dart';
import 'package:inventrix/features/payments/domain/usecases/reverse_payment.dart';
import 'package:inventrix/features/purchases/data/repositories/drift_purchase_repository.dart';
import 'package:inventrix/features/purchases/domain/entities/purchase_input.dart';
import 'package:inventrix/features/purchases/domain/services/purchase_line_builder.dart';
import 'package:inventrix/features/purchases/domain/usecases/post_purchase.dart';
import 'package:inventrix/features/purchases/domain/usecases/save_purchase_draft.dart';
import 'package:inventrix/features/returns/data/repositories/drift_return_repository.dart';
import 'package:inventrix/features/returns/domain/entities/return_document.dart';
import 'package:inventrix/features/returns/domain/entities/return_line.dart';
import 'package:inventrix/features/sales/data/repositories/drift_sales_repository.dart';
import 'package:inventrix/features/sales/domain/entities/sales_input.dart';
import 'package:inventrix/features/sales/domain/services/sales_line_builder.dart';
import 'package:inventrix/features/sales/domain/services/sales_stock_check.dart';
import 'package:inventrix/features/sales/domain/usecases/post_sale.dart';
import 'package:inventrix/features/sales/domain/usecases/save_sales_draft.dart';
import 'package:inventrix/features/suppliers/data/repositories/drift_supplier_repository.dart';
import 'package:inventrix/features/suppliers/domain/entities/supplier.dart';
import 'package:inventrix/shared/data/drift_audit_log_repository.dart';
import 'package:inventrix/shared/data/drift_document_sequence_repository.dart';
import 'package:inventrix/shared/domain/audit/audit_entry.dart';
import 'package:inventrix/shared/domain/audit/audit_log_repository.dart';
import 'package:inventrix/shared/domain/enums/document_status.dart';
import 'package:inventrix/shared/domain/enums/invoice_kind.dart';
import 'package:inventrix/shared/domain/value_objects/money.dart';
import 'package:inventrix/shared/domain/value_objects/quantity.dart';
import 'package:inventrix/shared/presentation/view_status.dart';

/// Keeps every entry it is given (the legacy table drops reason/metadata, the
/// production hash-chained recorder stores them).
class _RecordingAudit implements AuditLogRepository {
  _RecordingAudit(this.inner);

  final DriftAuditLogRepository inner;
  final List<AuditEntry> entries = [];

  @override
  Future<Result<void>> record(AuditEntry entry) {
    entries.add(entry);
    return inner.record(entry);
  }

  @override
  Future<Result<List<AuditEntry>>> forEntity(
    String entityType,
    String entityId, {
    int limit = 50,
  }) => inner.forEntity(entityType, entityId, limit: limit);
}

/// Credit limits, overrides and credit figures on a real in-memory database
/// with the real repositories and use cases.
void main() {
  late DataHarness h;
  late FakeClock clock;
  late DriftSalesRepository sales;
  late DriftPurchaseRepository purchases;
  late DriftPaymentRepository payments;
  late DriftReturnRepository returns;
  late DriftCreditRepository credits;
  late DriftInventoryRepository inventory;
  late _RecordingAudit audit;
  late SaveSalesDraft saveSale;
  late SavePurchaseDraft savePurchase;
  late PostSale rawPostSale;
  late PostPurchase rawPostPurchase;
  late CreditEnforcer enforcer;
  late PostSaleWithPayments postSaleWith;
  late PostPurchaseWithPayments postPurchaseWith;
  late RecordPayment record;
  late RecordRefund refund;
  late ReversePayment reverse;
  late GetPartyBalance balances;
  late GetPartyCreditSummary summary;
  late DriftCreditDefaultsRepository defaults;
  late CreditLimitResolver limits;
  late DefaultCreditLimits setDefault;
  late SetCreditLimit setLimit;
  late CreditLimitGuard guard;
  late InvoiceLedger ledger;
  late DriftCustomerRepository customers;
  var keys = 0;

  const setupOverride = CreditOverrideRequest(reason: 'test setup');

  /// Posts with an override, so tests can build a position that is over a
  /// limit. The enforcement itself is tested with [rawPostSale] below.
  Future<Result<Object?>> postSale(String id) =>
      rawPostSale(id, override: setupOverride);

  Future<Result<Object?>> postPurchase(String id) =>
      rawPostPurchase(id, override: setupOverride);

  Money inr(num amount) => Money.fromMinor(
    (amount * 100).round(),
    currencyCode: 'INR',
    decimalPlaces: 2,
  );

  Future<int> count(String table) async =>
      (await h.db.customSelect('SELECT COUNT(*) AS c FROM $table').getSingle())
          .read<int>('c');

  /// A sale draft of [qty] x 10.00 for customer c1 (no tax).
  Future<String> sale(int qty, {String customer = 'c1'}) async {
    final r = await saveSale(
      SalesDraftInput(
        customerId: customer,
        invoiceDate: DateTime.utc(2026, 2, 1),
        dueDate: DateTime.utc(2026, 3, 1),
        lines: [
          SalesLineInput(productId: 'p1', quantity: '$qty', unitPrice: '10'),
        ],
      ),
    );
    return r.valueOrNull!.id;
  }

  Future<String> purchase(int qty) async {
    final r = await savePurchase(
      PurchaseDraftInput(
        supplierId: 's1',
        invoiceDate: DateTime.utc(2026, 2, 1),
        dueDate: DateTime.utc(2026, 3, 1),
        lines: [
          PurchaseLineInput(productId: 'p1', quantity: '$qty', unitPrice: '10'),
        ],
      ),
    );
    return r.valueOrNull!.id;
  }

  Future<Result<dynamic>> pay(
    num amount, {
    PartyType type = PartyType.customer,
    String? party,
    List<AllocationRequest> to = const [],
  }) => record(
    RecordPaymentInput(
      partyType: type,
      partyId: party ?? (type == PartyType.customer ? 'c1' : 's1'),
      methodId: 'pm-cash',
      amount: inr(amount),
      paymentDate: DateTime.utc(2026, 2, 10),
      idempotencyKey: 'k${++keys}',
      allocations: to,
      reference: 'RCPT-$keys',
    ),
  );

  Future<Money> balanceOf(PartyType type, String id) async =>
      (await balances(type, id)).valueOrNull!.balance;

  Future<void> limit(PartyType type, String id, String text) async {
    final r = await setLimit(type, id, text);
    expect(r.isSuccess, isTrue);
  }

  /// The credit status of [id] after a payment of [payment]: what would still
  /// be owed against the limit. 0 shows the position as it is now.
  Future<CreditStatus> statusAfter(
    PartyType type,
    String id,
    num payment,
  ) async => (await guard.previewPayment(
    type: type,
    partyId: id,
    payment: inr(payment),
  )).valueOrNull!.status;

  setUp(() async {
    keys = 0;
    h = DataHarness();
    await h.db.initialize();
    clock = FakeClock();
    inventory = DriftInventoryRepository(h.db, h.settings, h.products);
    sales = DriftSalesRepository(h.db, h.settings);
    purchases = DriftPurchaseRepository(h.db, h.settings);
    payments = DriftPaymentRepository(h.db);
    returns = DriftReturnRepository(h.db);
    credits = DriftCreditRepository(h.db, h.settings);
    audit = _RecordingAudit(DriftAuditLogRepository(h.db));
    customers = DriftCustomerRepository(h.db, h.settings);
    final suppliers = DriftSupplierRepository(h.db, h.settings);
    final methods = DriftPaymentMethodRepository(h.db);
    final tx = DriftTransactionRunner(h.db);
    final sequences = DriftDocumentSequenceRepository(h.db);
    final ids = SequentialIds();
    final parties = PartyDirectory(customers: customers, suppliers: suppliers);
    ledger = InvoiceLedger(
      sales: sales,
      purchases: purchases,
      payments: payments,
      returns: returns,
    );
    balances = GetPartyBalance(
      parties: parties,
      sales: sales,
      purchases: purchases,
      payments: payments,
      returns: returns,
      settings: h.settings,
    );
    defaults = DriftCreditDefaultsRepository(h.db, h.settings);
    limits = CreditLimitResolver(credits: credits, defaults: defaults);
    setDefault = DefaultCreditLimits(
      defaults: defaults,
      settings: h.settings,
      audit: audit,
      transactions: tx,
      ids: ids,
      clock: clock,
    );
    guard = DefaultCreditLimitGuard(balances: balances, limits: limits);
    enforcer = CreditEnforcer(
      balances: balances,
      limits: limits,
      credits: credits,
      audit: audit,
      ids: ids,
    );
    summary = GetPartyCreditSummary(
      balances: balances,
      ledger: ledger,
      payments: payments,
      credits: credits,
      limits: limits,
      clock: clock,
    );
    setLimit = SetCreditLimit(
      credits: credits,
      parties: parties,
      settings: h.settings,
      audit: audit,
      transactions: tx,
      ids: ids,
      clock: clock,
    );
    saveSale = SaveSalesDraft(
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
    savePurchase = SavePurchaseDraft(
      purchases: purchases,
      suppliers: suppliers,
      lineBuilder: PurchaseLineBuilder(
        products: h.products,
        units: h.units,
        taxRates: h.taxRates,
      ),
      settings: h.settings,
      audit: audit,
      transactions: tx,
      ids: ids,
      clock: clock,
    );
    rawPostSale = PostSale(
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
    rawPostPurchase = PostPurchase(
      purchases: purchases,
      suppliers: suppliers,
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
    final allocationChecker = AllocationChecker(ledger);
    record = RecordPayment(
      payments: payments,
      methods: methods,
      parties: parties,
      allocations: allocationChecker,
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
    reverse = ReversePayment(
      payments: payments,
      ledger: ledger,
      audit: audit,
      transactions: tx,
      ids: ids,
      clock: clock,
    );
    final recorder = PaymentPlanRecorder(recordPayment: record, clock: clock);
    postSaleWith = PostSaleWithPayments(
      sales: sales,
      post: rawPostSale,
      recorder: recorder,
      transactions: tx,
    );
    postPurchaseWith = PostPurchaseWithPayments(
      purchases: purchases,
      post: rawPostPurchase,
      recorder: recorder,
      transactions: tx,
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
      quantity: '1000',
      reason: 'test stock',
      unitCost: '4',
    );
    await customers.create(
      Customer(
        id: 'c1',
        name: 'Acme Traders',
        openingBalance: inr(0),
        createdAt: t0,
        updatedAt: t0,
      ),
    );
    await suppliers.create(
      Supplier(
        id: 's1',
        name: 'Acme Supplies',
        openingBalance: inr(0),
        createdAt: t0,
        updatedAt: t0,
      ),
    );
  });
  tearDown(() => h.close());

  group('customer credit limit', () {
    test('no limit: sales post freely and the summary says so', () async {
      expect((await postSale(await sale(50))).isSuccess, isTrue);
      final s = (await summary(PartyType.customer, 'c1')).valueOrNull!;
      expect(s.limit, isNull);
      expect(s.available, isNull);
      expect(s.totalInvoiced, inr(500));
      expect(s.outstanding, inr(500));
      expect(s.isOverLimit, isFalse);
      expect(
        await statusAfter(PartyType.customer, 'c1', 0),
        CreditStatus.noLimit,
      );
    });

    test('posting over the limit needs an override (details below)', () async {
      await limit(PartyType.customer, 'c1', '250');
      expect((await rawPostSale(await sale(20))).isSuccess, isTrue); // 200
      final over = await rawPostSale(await sale(10)); // 300
      expect(over.failureOrNull, isA<CreditLimitExceededFailure>());
      expect(await balanceOf(PartyType.customer, 'c1'), inr(200));
      expect(await count('credit_overrides'), 0);
    });

    test(
      'a sale of 5250 with 250 paid is reported against a limit of 2000',
      () async {
        await limit(PartyType.customer, 'c1', '2000');
        await postSale(await sale(525)); // 5,250
        final c = (await guard.previewPayment(
          type: PartyType.customer,
          partyId: 'c1',
          payment: inr(250),
        )).valueOrNull!;
        expect(c.status, CreditStatus.exceeded);
        expect(c.balance, inr(5250));
        expect(c.projected, inr(5000));
        expect(c.overBy, inr(3000));
        // a bigger payment brings it within the limit
        expect(
          await statusAfter(PartyType.customer, 'c1', 4000),
          CreditStatus.ok,
        );
        expect(
          await statusAfter(PartyType.customer, 'c1', 3500),
          CreditStatus.warning,
        );
      },
    );

    test('exactly at the limit is within it, one unit over is not', () async {
      await limit(PartyType.customer, 'c1', '250');
      await postSale(await sale(30)); // 300
      expect(
        await statusAfter(PartyType.customer, 'c1', 50),
        CreditStatus.warning,
      ); // 250
      expect(
        await statusAfter(PartyType.customer, 'c1', 49.99),
        CreditStatus.exceeded,
      );
    });

    test('warning from 80 percent, exceeded above 100', () async {
      await limit(PartyType.customer, 'c1', '250');
      await postSale(await sale(30)); // 300
      expect(
        await statusAfter(PartyType.customer, 'c1', 100),
        CreditStatus.warning,
      ); // 200 = 80 %
      expect(
        await statusAfter(PartyType.customer, 'c1', 101),
        CreditStatus.ok,
      ); // 199
      expect(
        await statusAfter(PartyType.customer, 'c1', 0),
        CreditStatus.exceeded,
      );
      final c = (await guard.previewPayment(
        type: PartyType.customer,
        partyId: 'c1',
        payment: inr(100),
      )).valueOrNull!;
      expect(c.availableAfter, inr(50));
      expect(c.projected, inr(200));
    });

    test('once recorded, the balance already contains the payment', () async {
      await limit(PartyType.customer, 'c1', '2000');
      await postSale(await sale(525)); // 5,250
      final s = (await summary(PartyType.customer, 'c1')).valueOrNull!;
      await pay(
        250,
        to: AllocationPlanner.oldestFirst(s.openInvoices, inr(250)),
      );
      final c = (await guard.previewPayment(
        type: PartyType.customer,
        partyId: 'c1',
        payment: inr(0),
      )).valueOrNull!;
      expect(c.projected, inr(5000));
      expect(c.status, CreditStatus.exceeded);
    });

    test(
      'a payment is never blocked, even when it leaves the party over',
      () async {
        await limit(PartyType.customer, 'c1', '100');
        await postSale(await sale(50)); // 500
        expect((await pay(10)).isSuccess, isTrue);
        expect(await balanceOf(PartyType.customer, 'c1'), inr(490));
      },
    );

    test('walk-in sales have no customer and no limit', () async {
      final r = await saveSale(
        SalesDraftInput(
          invoiceDate: DateTime.utc(2026, 2, 1),
          lines: [
            SalesLineInput(productId: 'p1', quantity: '10', unitPrice: '10'),
          ],
        ),
      );
      expect((await postSale(r.valueOrNull!.id)).isSuccess, isTrue);
    });
  });

  group('credit moves with payments, advances and returns', () {
    test('partial and multiple payments free up credit step by step', () async {
      await limit(PartyType.customer, 'c1', '250');
      await postSale(await sale(10));
      await postSale(await sale(10)); // 200
      await postSale(await sale(10)); // 300: posting is not blocked

      final open = (await summary(PartyType.customer, 'c1')).valueOrNull!;
      expect(open.openInvoices.length, 2);
      // partial payment: allocated oldest first
      await pay(
        60,
        to: AllocationPlanner.oldestFirst(open.openInvoices, inr(60)),
      );
      expect(await balanceOf(PartyType.customer, 'c1'), inr(140));
      var s = (await summary(PartyType.customer, 'c1')).valueOrNull!;
      expect(s.totalPaid, inr(60));
      expect(s.openInvoices.first.outstanding, inr(40)); // 100 - 60
      expect(s.available, inr(110));

      // a second payment settles the first invoice and part of the next
      await pay(80, to: AllocationPlanner.oldestFirst(s.openInvoices, inr(80)));
      s = (await summary(PartyType.customer, 'c1')).valueOrNull!;
      expect(s.outstanding, inr(60));
      expect(s.openInvoices.single.outstanding, inr(60));
      expect(s.totalPaid, inr(140));
      expect(s.payments.length, 2);
      expect((await postSale(await sale(10))).isSuccess, isTrue); // 160
    });

    test('full payment clears the balance', () async {
      await postSale(await sale(10));
      final s = (await summary(PartyType.customer, 'c1')).valueOrNull!;
      await pay(
        100,
        to: AllocationPlanner.oldestFirst(s.openInvoices, inr(100)),
      );
      final after = (await summary(PartyType.customer, 'c1')).valueOrNull!;
      expect(after.outstanding, inr(0));
      expect(after.advance, inr(0));
      expect(after.openInvoices, isEmpty);
    });

    test('an overpayment is kept as an explicit advance', () async {
      await postSale(await sale(10));
      final s = (await summary(PartyType.customer, 'c1')).valueOrNull!;
      await pay(
        150,
        to: AllocationPlanner.oldestFirst(s.openInvoices, inr(150)),
      );
      final after = (await summary(PartyType.customer, 'c1')).valueOrNull!;
      expect(after.outstanding, inr(0));
      expect(after.advance, inr(50));
      expect(after.openInvoices, isEmpty);
    });

    test(
      'an advance counts against new sales; limit 0 means no credit',
      () async {
        await limit(PartyType.customer, 'c1', '0');
        await pay(500); // no invoice: pure advance
        expect(
          (await summary(PartyType.customer, 'c1')).valueOrNull!.advance,
          inr(500),
        );
        expect((await postSale(await sale(10))).isSuccess, isTrue); // -400
        expect((await postSale(await sale(40))).isSuccess, isTrue); // 0
        expect((await postSale(await sale(1))).isSuccess, isTrue); // owes 10
        // limit 0 means no credit: anything still owed is over it
        expect(
          await statusAfter(PartyType.customer, 'c1', 0),
          CreditStatus.exceeded,
        );
        expect(
          await statusAfter(PartyType.customer, 'c1', 10),
          CreditStatus.ok,
        );
      },
    );

    test(
      'lowering the limit below the balance only changes the status',
      () async {
        await limit(PartyType.customer, 'c1', '1000');
        await postSale(await sale(20)); // 200
        await limit(PartyType.customer, 'c1', '100');
        final s = (await summary(PartyType.customer, 'c1')).valueOrNull!;
        expect(s.outstanding, inr(200)); // untouched
        expect(s.isOverLimit, isTrue);
        expect(s.overLimitBy, inr(100));
        expect(s.available, inr(0));
        expect(
          await statusAfter(PartyType.customer, 'c1', 0),
          CreditStatus.exceeded,
        );
        expect((await pay(50)).isSuccess, isTrue); // payments always allowed
        // raising it again
        await limit(PartyType.customer, 'c1', '1000');
        expect(await statusAfter(PartyType.customer, 'c1', 0), CreditStatus.ok);
      },
    );

    test('a reversed payment brings the debt (and the warning) back', () async {
      await limit(PartyType.customer, 'c1', '150');
      await postSale(await sale(10));
      final s = (await summary(PartyType.customer, 'c1')).valueOrNull!;
      final p = (await pay(
        100,
        to: AllocationPlanner.oldestFirst(s.openInvoices, inr(100)),
      )).valueOrNull;
      expect((await postSale(await sale(10))).isSuccess, isTrue); // 100 owed
      expect(
        (await reverse(p.id as String, reason: 'Cheque bounced')).isSuccess,
        isTrue,
      );
      expect(await balanceOf(PartyType.customer, 'c1'), inr(200));
      expect(
        await statusAfter(PartyType.customer, 'c1', 0),
        CreditStatus.exceeded,
      );
    });

    test('a refund puts the money back on the balance', () async {
      await pay(100); // advance
      final p = (await payments.search(
        const PaymentFilter(partyType: PartyType.customer, partyId: 'c1'),
      )).valueOrNull!.single;
      expect(await balanceOf(PartyType.customer, 'c1'), inr(-100));
      final r = await refund(
        RecordRefundInput(
          paymentId: p.id,
          amount: inr(40),
          refundDate: DateTime.utc(2026, 2, 11),
          reason: 'Customer changed mind',
          idempotencyKey: 'rf1',
        ),
      );
      expect(r.isSuccess, isTrue);
      expect(await balanceOf(PartyType.customer, 'c1'), inr(-60));
    });

    test('overdue amount counts only invoices past their due date', () async {
      await postSale(await sale(10)); // due 2026-03-01
      var s = (await summary(PartyType.customer, 'c1')).valueOrNull!;
      expect(s.overdue, inr(0)); // clock is 2026-01-01
      clock.advance(const Duration(days: 90));
      s = (await summary(PartyType.customer, 'c1')).valueOrNull!;
      expect(s.overdue, inr(100));
      await pay(30, to: AllocationPlanner.oldestFirst(s.openInvoices, inr(30)));
      s = (await summary(PartyType.customer, 'c1')).valueOrNull!;
      expect(s.overdue, inr(70));
    });

    test('a sales return lowers the balance and restores credit', () async {
      await limit(PartyType.customer, 'c1', '120');
      await postSale(await sale(10)); // 100
      expect(
        await statusAfter(PartyType.customer, 'c1', 0),
        CreditStatus.warning,
      ); // 100 of 120
      final invoice = (await ledger.postedFor(
        PartyType.customer,
        'c1',
      )).valueOrNull!.single;
      final line = (await sales.getById(invoice.id)).valueOrNull!.lines.single;
      await returns.insert(
        ReturnDocument(
          id: 'r1',
          kind: InvoiceKind.sales,
          number: 'SRN-000001',
          invoiceId: invoice.id,
          invoiceNumber: invoice.number!,
          partyId: 'c1',
          partyName: 'Acme Traders',
          returnDate: DateTime.utc(2026, 2, 5),
          reason: 'Faulty',
          idempotencyKey: 'rk1',
          createdAt: DateTime.utc(2026, 2, 5, 9),
          lines: [
            ReturnLine(
              id: 'rl1',
              lineNo: 1,
              invoiceLineId: line.id,
              productId: 'p1',
              productName: line.productName,
              sku: line.sku,
              unitSymbol: 'pcs',
              unitDecimalPlaces: 0,
              quantity: Quantity.fromMilli(4000),
              net: inr(40),
              tax: inr(0),
              restocked: false,
              stockCost: inr(0),
            ),
          ],
        ),
      );
      final s = (await summary(PartyType.customer, 'c1')).valueOrNull!;
      expect(s.balance.returns, inr(40));
      expect(s.outstanding, inr(60));
      expect(s.available, inr(60));
      expect(
        await statusAfter(PartyType.customer, 'c1', 0),
        CreditStatus.ok,
      ); // 60 of 120
      expect((await postSale(await sale(5))).isSuccess, isTrue); // 110
    });
  });

  group('supplier credit limit (payables)', () {
    test('posting a purchase over the limit needs an override', () async {
      await limit(PartyType.supplier, 's1', '300');
      expect((await rawPostPurchase(await purchase(20))).isSuccess, isTrue);
      final over = await rawPostPurchase(await purchase(20)); // 400
      expect(over.failureOrNull, isA<CreditLimitExceededFailure>());
      expect(await balanceOf(PartyType.supplier, 's1'), inr(200));
      expect(await count('credit_overrides'), 0);
    });

    test(
      'what we still owe after a payment is reported against the limit',
      () async {
        await limit(PartyType.supplier, 's1', '2000');
        await postPurchase(await purchase(525)); // 5,250
        final c = (await guard.previewPayment(
          type: PartyType.supplier,
          partyId: 's1',
          payment: inr(250),
        )).valueOrNull!;
        expect(c.partyType, PartyType.supplier);
        expect(c.status, CreditStatus.exceeded);
        expect(c.projected, inr(5000));
        expect(c.overBy, inr(3000));
        expect(
          await statusAfter(PartyType.supplier, 's1', 4000),
          CreditStatus.ok,
        );
      },
    );

    test(
      'paying the supplier brings the balance back within the limit',
      () async {
        await limit(PartyType.supplier, 's1', '300');
        await postPurchase(await purchase(40)); // 400
        expect(
          await statusAfter(PartyType.supplier, 's1', 0),
          CreditStatus.exceeded,
        );
        final s = (await summary(PartyType.supplier, 's1')).valueOrNull!;
        await pay(
          150,
          type: PartyType.supplier,
          to: AllocationPlanner.oldestFirst(s.openInvoices, inr(150)),
        );
        expect(await balanceOf(PartyType.supplier, 's1'), inr(250));
        expect(
          await statusAfter(PartyType.supplier, 's1', 0),
          CreditStatus.warning,
        );
      },
    );

    test('a customer limit does not affect suppliers and vice versa', () async {
      await limit(PartyType.customer, 'c1', '10');
      expect((await postPurchase(await purchase(20))).isSuccess, isTrue);
      expect(
        (await summary(PartyType.supplier, 's1')).valueOrNull!.limit,
        isNull,
      );
      expect(
        await statusAfter(PartyType.supplier, 's1', 0),
        CreditStatus.noLimit,
      );
    });
  });

  group('limit management', () {
    test('set, change, clear and zero are stored and audited', () async {
      await limit(PartyType.customer, 'c1', '5000.50');
      expect(
        (await credits.limitOf(PartyType.customer, 'c1')).valueOrNull,
        inr(5000.5),
      );
      await limit(PartyType.customer, 'c1', '0');
      expect(
        (await credits.limitOf(PartyType.customer, 'c1')).valueOrNull,
        inr(0),
      );
      await limit(PartyType.customer, 'c1', '');
      expect(
        (await credits.limitOf(PartyType.customer, 'c1')).valueOrNull,
        isNull,
      );
      expect(
        audit.entries
            .map((e) => e.action)
            .where((a) => a.startsWith('credit_limit'))
            .toList(),
        ['credit_limit_set', 'credit_limit_set', 'credit_limit_removed'],
      );
      final cleared = audit.entries.last;
      expect(cleared.previousValues, {'creditLimitMinor': 0});
      expect(cleared.newValues, {'creditLimitMinor': null});
    });

    test('the same value again changes and records nothing', () async {
      await limit(PartyType.customer, 'c1', '100');
      final before = await count('audit_logs');
      await limit(PartyType.customer, 'c1', '100.00');
      expect(await count('audit_logs'), before);
    });

    test('bad input and unknown parties are rejected', () async {
      for (final bad in ['abc', '-5', '1e5', '10.999', '99999999999999']) {
        final r = await setLimit(PartyType.customer, 'c1', bad);
        expect(r.failureOrNull, isA<ValidationFailure>());
      }
      expect(
        (await setLimit(PartyType.customer, 'nobody', '5')).failureOrNull,
        isA<NotFoundFailure>(),
      );
      expect(
        (await credits.limitOf(PartyType.customer, 'c1')).valueOrNull,
        isNull,
      );
    });

    test('a limit in another currency never reads as no limit', () async {
      await limit(PartyType.customer, 'c1', '100');
      await h.db.customStatement(
        "UPDATE customers SET credit_limit_currency = 'USD' WHERE id = 'c1'",
      );
      expect(
        (await credits.limitOf(PartyType.customer, 'c1')).failureOrNull,
        isA<ValidationFailure>(),
      );
      // posting fails closed instead of ignoring the limit
      final r = await postSale(await sale(1));
      expect(r.isFailure, isTrue);
      expect(await count('stock_movements'), 1);
      await limit(PartyType.customer, 'c1', '100'); // set it again
      expect((await postSale(await sale(1))).isSuccess, isTrue);
    });

    test('the database refuses negative limits and edits of overrides', () async {
      await expectLater(
        h.db.customStatement(
          'UPDATE customers SET credit_limit_minor = -1 WHERE id = ?',
          ['c1'],
        ),
        throwsA(anything),
      );
      // Overrides recorded by older versions stay as an immutable history.
      final id = await sale(10);
      await h.db.customStatement(
        'INSERT INTO credit_overrides (id, party_type, party_id, '
        'document_type, document_id, currency_code, limit_minor, '
        'balance_minor, increase_minor, projected_minor, reason, created_at) '
        "VALUES ('o1','customer','c1','sales_invoice',?, 'INR',1000,0,1000,"
        "1000,'for the test',1)",
        [id],
      );
      await expectLater(
        h.db.customStatement('UPDATE credit_overrides SET reason = reason'),
        throwsA(anything),
      );
      await expectLater(
        h.db.customStatement('DELETE FROM credit_overrides'),
        throwsA(anything),
      );
      await expectLater(
        h.db.customStatement(
          'INSERT INTO credit_overrides (id, party_type, party_id, '
          'document_type, document_id, currency_code, limit_minor, '
          'balance_minor, increase_minor, projected_minor, reason, created_at) '
          "VALUES ('x','customer','c1','sales_invoice',?, 'INR',1,1,1,1,"
          "'second override',1)",
          [id],
        ),
        throwsA(anything),
      );
    });
  });

  group('PartyCreditCubit', () {
    PartyCreditCubit build() =>
        PartyCreditCubit(getSummary: summary, setLimit: setLimit);

    test('loads the credit figures of a customer', () async {
      await postSale(await sale(10));
      final cubit = build();
      await cubit.load(PartyType.customer, 'c1');
      expect(cubit.state.status, ViewStatus.loaded);
      expect(cubit.state.summary!.outstanding, inr(100));
      await cubit.close();
    });

    test('saving a limit updates the card and confirms', () async {
      final cubit = build();
      await cubit.load(PartyType.customer, 'c1');
      await cubit.saveLimit('500');
      expect(cubit.state.summary!.limit, inr(500));
      expect(cubit.state.summary!.available, inr(500));
      expect(cubit.state.message, 'Credit limit saved.');
      await cubit.saveLimit('');
      expect(cubit.state.summary!.limit, isNull);
      expect(cubit.state.message, 'Credit limit removed.');
      await cubit.close();
    });

    test('a bad limit shows the reason and keeps the old limit', () async {
      final cubit = build();
      await cubit.load(PartyType.customer, 'c1');
      await cubit.saveLimit('100');
      await cubit.saveLimit('abc');
      expect(cubit.state.message, contains('number'));
      expect(cubit.state.summary!.limit, inr(100));
      expect(cubit.state.busy, isFalse);
      await cubit.close();
    });

    test('an unknown party ends in a failure state', () async {
      final cubit = build();
      await cubit.load(PartyType.customer, 'nobody');
      expect(cubit.state.status, ViewStatus.failure);
      await cubit.close();
    });
  });

  test('the party balance and the invoice figures never disagree', () async {
    await limit(PartyType.customer, 'c1', '100000');
    // several invoices, partial / over / refunded / reversed payments
    final ids = [await sale(10), await sale(7), await sale(3)];
    for (final id in ids) {
      await postSale(id);
    }
    var s = (await summary(PartyType.customer, 'c1')).valueOrNull!;
    final inv = s.openInvoices;
    await pay(
      40,
      to: [AllocationRequest(invoiceId: inv[0].id, amount: inr(40))],
    ); // partial
    final big = (await pay(
      130,
      to: [
        AllocationRequest(invoiceId: inv[1].id, amount: inr(70)),
        AllocationRequest(invoiceId: inv[2].id, amount: inr(30)),
      ],
    )).valueOrNull; // 30 left as advance
    await reverse(big.id as String, reason: 'Wrong amount'); // undone
    await pay(25); // advance
    s = (await summary(PartyType.customer, 'c1')).valueOrNull!;

    var outstanding = inr(0);
    var credit = inr(0);
    var netPaid = inr(0);
    final all = (await ledger.postedFor(PartyType.customer, 'c1')).valueOrNull!;
    for (final i in all) {
      outstanding += i.outstanding;
      credit += i.credit;
      netPaid += i.netPaid;
    }
    final unallocated = s.balance.payments - s.balance.refunds - netPaid;
    expect(unallocated.isNegative, isFalse);
    expect(
      s.balance.balance,
      s.balance.opening + outstanding - credit - unallocated,
    );
    expect(s.outstanding - s.advance, s.balance.balance);
    expect(s.balance.balance, inr(200 - 40 - 25));
  });

  group('default credit limit', () {
    Future<void> defaultFor(PartyType type, String text) async {
      final r = await setDefault.set(type, text);
      expect(r.isSuccess, isTrue, reason: '$r');
    }

    test('applies to a customer without a limit of its own', () async {
      await defaultFor(PartyType.customer, '250');
      expect((await postSale(await sale(10))).isSuccess, isTrue); // 100
      expect((await postSale(await sale(10))).isSuccess, isTrue); // 200
      expect((await postSale(await sale(10))).isSuccess, isTrue); // 300
      expect(
        await statusAfter(PartyType.customer, 'c1', 0),
        CreditStatus.exceeded,
      );
      expect(
        await statusAfter(PartyType.customer, 'c1', 100),
        CreditStatus.warning,
      ); // 200
      final s = (await summary(PartyType.customer, 'c1')).valueOrNull!;
      expect(s.limit, inr(250));
      expect(s.limitSource, CreditLimitSource.defaultLimit);
      expect(s.available, inr(0));
    });

    test('applies to a supplier, separately from customers', () async {
      await defaultFor(PartyType.supplier, '300');
      // customers have no default: no limit
      expect((await postSale(await sale(50))).isSuccess, isTrue);
      expect(
        await statusAfter(PartyType.customer, 'c1', 0),
        CreditStatus.noLimit,
      );
      expect((await postPurchase(await purchase(20))).isSuccess, isTrue); // 200
      expect((await postPurchase(await purchase(20))).isSuccess, isTrue); // 400
      expect(
        await statusAfter(PartyType.supplier, 's1', 0),
        CreditStatus.exceeded,
      );
      expect(
        await statusAfter(PartyType.supplier, 's1', 150),
        CreditStatus.ok,
      ); // 250
    });

    test('a limit of its own beats the default', () async {
      await defaultFor(PartyType.customer, '250');
      await limit(PartyType.customer, 'c1', '1000');
      expect((await postSale(await sale(50))).isSuccess, isTrue); // 500
      // within its own limit, though over the default of 250
      expect(await statusAfter(PartyType.customer, 'c1', 0), CreditStatus.ok);
      final s = (await summary(PartyType.customer, 'c1')).valueOrNull!;
      expect(s.limit, inr(1000));
      expect(s.limitSource, CreditLimitSource.own);
    });

    test('a lower limit of its own also beats a higher default', () async {
      await defaultFor(PartyType.customer, '1000');
      await limit(PartyType.customer, 'c1', '100');
      await postSale(await sale(20)); // 200
      expect(
        await statusAfter(PartyType.customer, 'c1', 0),
        CreditStatus.exceeded,
      );
    });

    test('unlimited beats the default', () async {
      await defaultFor(PartyType.customer, '100');
      expect(
        (await setLimit.unlimited(PartyType.customer, 'c1')).isSuccess,
        isTrue,
      );
      expect((await postSale(await sale(50))).isSuccess, isTrue);
      expect(
        await statusAfter(PartyType.customer, 'c1', 0),
        CreditStatus.noLimit,
      );
      final s = (await summary(PartyType.customer, 'c1')).valueOrNull!;
      expect(s.limit, isNull);
      expect(s.limitSource, CreditLimitSource.unlimited);
    });

    test('removing the own limit goes back to the default', () async {
      await defaultFor(PartyType.customer, '250');
      await limit(PartyType.customer, 'c1', '1000');
      await limit(PartyType.customer, 'c1', '');
      final s = (await summary(PartyType.customer, 'c1')).valueOrNull!;
      expect(s.limitSource, CreditLimitSource.defaultLimit);
      expect(s.limit, inr(250));
    });

    test('setting an own limit after unlimited clears unlimited', () async {
      await setLimit.unlimited(PartyType.customer, 'c1');
      await limit(PartyType.customer, 'c1', '500');
      expect(
        (await credits.isUnlimited(PartyType.customer, 'c1')).valueOrNull,
        isFalse,
      );
      expect(
        (await summary(PartyType.customer, 'c1')).valueOrNull!.limitSource,
        CreditLimitSource.own,
      );
    });

    test('changing the default changes parties that follow it only', () async {
      await defaultFor(PartyType.customer, '250');
      await customers.create(
        Customer(
          id: 'c2',
          name: 'Own Limit Ltd',
          openingBalance: inr(0),
          createdAt: t0,
          updatedAt: t0,
        ),
      );
      await limit(PartyType.customer, 'c2', '100');
      await defaultFor(PartyType.customer, '900');
      final c1 = (await summary(PartyType.customer, 'c1')).valueOrNull!;
      final c2 = (await summary(PartyType.customer, 'c2')).valueOrNull!;
      expect(c1.limit, inr(900));
      expect(c2.limit, inr(100));
    });

    test('lowering the default never changes existing balances', () async {
      expect((await postSale(await sale(30))).isSuccess, isTrue); // 300
      await defaultFor(PartyType.customer, '100');
      expect(await balanceOf(PartyType.customer, 'c1'), inr(300));
      final s = (await summary(PartyType.customer, 'c1')).valueOrNull!;
      expect(s.isOverLimit, isTrue);
      expect(
        await statusAfter(PartyType.customer, 'c1', 0),
        CreditStatus.exceeded,
      );
    });

    test('removing the default means no limit again', () async {
      await defaultFor(PartyType.customer, '100');
      await defaultFor(PartyType.customer, '');
      expect((await postSale(await sale(50))).isSuccess, isTrue);
      expect(
        await statusAfter(PartyType.customer, 'c1', 0),
        CreditStatus.noLimit,
      );
      expect((await setDefault.get(PartyType.customer)).valueOrNull, isNull);
    });

    test('a zero default means no credit', () async {
      await defaultFor(PartyType.customer, '0');
      await postSale(await sale(1)); // owes 10
      expect(
        await statusAfter(PartyType.customer, 'c1', 0),
        CreditStatus.exceeded,
      );
      expect(await statusAfter(PartyType.customer, 'c1', 10), CreditStatus.ok);
    });

    test('existing parties follow the default without any migration', () async {
      // c1 was created before any default existed and has no own limit.
      await defaultFor(PartyType.customer, '50');
      await postSale(await sale(10)); // 100
      expect(
        await statusAfter(PartyType.customer, 'c1', 0),
        CreditStatus.exceeded,
      );
    });

    test('invalid defaults are rejected and keep the old one', () async {
      await defaultFor(PartyType.customer, '100');
      for (final bad in ['abc', '-5', '99999999999999999']) {
        final r = await setDefault.set(PartyType.customer, bad);
        expect(r.failureOrNull, isA<ValidationFailure>(), reason: bad);
      }
      expect((await setDefault.get(PartyType.customer)).valueOrNull, inr(100));
    });

    test(
      'a default in another currency fails instead of reading as none',
      () async {
        await defaultFor(PartyType.customer, '100');
        await h.db.customStatement(
          "UPDATE app_settings SET value = 'USD' WHERE key = 'currency_code'",
        );
        final r = await setDefault.get(PartyType.customer);
        expect(r.failureOrNull, isA<ValidationFailure>());
        expect(
          (await summary(PartyType.customer, 'c1')).failureOrNull,
          isA<ValidationFailure>(),
        );
      },
    );

    test('changes are audited', () async {
      await defaultFor(PartyType.customer, '100');
      await defaultFor(PartyType.customer, '100'); // unchanged: no entry
      await defaultFor(PartyType.customer, '');
      await setLimit.unlimited(PartyType.customer, 'c1');
      await setLimit.unlimited(PartyType.customer, 'c1'); // unchanged
      final actions = audit.entries.map((e) => e.action).toList();
      expect(
        actions.where((a) => a.startsWith('default_credit_limit')).toList(),
        ['default_credit_limit_set', 'default_credit_limit_removed'],
      );
      expect(actions.where((a) => a == 'credit_limit_unlimited').length, 1);
    });
  });

  // ---------------------------------------------------------------------
  // Transaction-time enforcement (see docs/workflows/credit.md)
  // ---------------------------------------------------------------------

  PaymentPlan plan(List<(String, num)> parts) => PaymentPlan([
    for (final (method, amount) in parts)
      PaymentPlanLine(methodId: method, amount: inr(amount)),
  ]);

  Future<String> saleAt(int qty, String price, {String customer = 'c1'}) async {
    final r = await saveSale(
      SalesDraftInput(
        customerId: customer,
        invoiceDate: DateTime.utc(2026, 2, 1),
        dueDate: DateTime.utc(2026, 3, 1),
        lines: [
          SalesLineInput(productId: 'p1', quantity: '$qty', unitPrice: price),
        ],
      ),
    );
    return r.valueOrNull!.id;
  }

  Future<DocumentStatus> saleStatus(String id) async =>
      (await sales.getById(id)).valueOrNull!.status;

  Future<DocumentStatus> purchaseStatus(String id) async =>
      (await purchases.getById(id)).valueOrNull!.status;

  group('credit limit enforced when a sale is posted', () {
    test('no limit, unlimited and no configuration never restrict', () async {
      expect((await rawPostSale(await sale(900))).isSuccess, isTrue);
      await setLimit.unlimited(PartyType.customer, 'c1');
      await setDefault.set(PartyType.customer, '10');
      expect((await rawPostSale(await sale(50))).isSuccess, isTrue);
      expect(await count('credit_overrides'), 0);
    });

    test(
      'below the limit and exactly at it are allowed, one unit over is not',
      () async {
        await limit(PartyType.customer, 'c1', '500');
        expect((await rawPostSale(await sale(40))).isSuccess, isTrue); // 400
        expect((await rawPostSale(await sale(10))).isSuccess, isTrue); // 500
        expect(await balanceOf(PartyType.customer, 'c1'), inr(500));
        final over = await sale(1); // 510
        expect(
          (await rawPostSale(over)).failureOrNull,
          isA<CreditLimitExceededFailure>(),
        );
        expect(await saleStatus(over), DocumentStatus.draft);
        expect(await count('credit_overrides'), 0);
      },
    );

    test('a zero limit means no credit', () async {
      await limit(PartyType.customer, 'c1', '0');
      final id = await sale(1);
      expect(
        (await rawPostSale(id)).failureOrNull,
        isA<CreditLimitExceededFailure>(),
      );
      // paid in full there is nothing unpaid, so it is allowed
      final paid = await postSaleWith(id, plan: plan([('pm-cash', 10)]));
      expect(paid.isSuccess, isTrue);
      expect(await balanceOf(PartyType.customer, 'c1'), inr(0));
    });

    test('the default limit applies, an own limit beats it', () async {
      await setDefault.set(PartyType.customer, '100');
      expect(
        (await rawPostSale(await sale(11))).failureOrNull,
        isA<CreditLimitExceededFailure>(),
      );
      await limit(PartyType.customer, 'c1', '200');
      expect((await rawPostSale(await sale(11))).isSuccess, isTrue); // 110
    });

    test('the refusal carries the figures and posts nothing', () async {
      await limit(PartyType.customer, 'c1', '250');
      await rawPostSale(await sale(10));
      await rawPostSale(await sale(10)); // 200 owed
      final id = await sale(10); // +100 = 300
      final movements = await count('stock_movements');
      final f =
          (await rawPostSale(id)).failureOrNull! as CreditLimitExceededFailure;
      expect(f.partyIsCustomer, isTrue);
      expect(f.partyName, 'Acme Traders');
      expect(f.limitMinor, 25000);
      expect(f.balanceMinor, 20000);
      expect(f.increaseMinor, 10000);
      expect(await saleStatus(id), DocumentStatus.draft);
      expect(await count('stock_movements'), movements);
      expect(await balanceOf(PartyType.customer, 'c1'), inr(200));
      expect(await count('credit_overrides'), 0);
    });

    test('an approved override posts and is stored and audited', () async {
      await limit(PartyType.customer, 'c1', '250');
      await rawPostSale(await sale(20)); // 200 owed
      final id = await sale(10);
      final r = await rawPostSale(
        id,
        override: const CreditOverrideRequest(reason: '  Long-time   client '),
      );
      expect(r.isSuccess, isTrue);
      expect(await saleStatus(id), DocumentStatus.posted);
      expect(await balanceOf(PartyType.customer, 'c1'), inr(300));
      final saved = (await credits.overridesOf(
        PartyType.customer,
        'c1',
      )).valueOrNull!;
      expect(saved, hasLength(1));
      expect(saved.single.documentType, 'sales_invoice');
      expect(saved.single.documentId, id);
      expect(saved.single.reason, 'Long-time client');
      expect(saved.single.limitMinor, 25000);
      expect(saved.single.balanceMinor, 20000);
      expect(saved.single.increaseMinor, 10000);
      expect(saved.single.projectedMinor, 30000);
      final entry = audit.entries.singleWhere(
        (e) => e.action == 'credit_limit_overridden',
      );
      expect(entry.entityType, 'sales_invoice');
      expect(entry.entityId, id);
      expect(entry.reason, 'Long-time client');
      // shown on the credit card
      final s = (await summary(PartyType.customer, 'c1')).valueOrNull!;
      expect(s.overrides, hasLength(1));
      expect(s.isOverLimit, isTrue);
    });

    test(
      'a missing, short or long reason is refused and nothing is kept',
      () async {
        await limit(PartyType.customer, 'c1', '50');
        final id = await sale(10);
        for (final reason in ['', '    ', 'abcd', 'x' * 201]) {
          final r = await rawPostSale(
            id,
            override: CreditOverrideRequest(reason: reason),
          );
          expect(r.failureOrNull, isA<ValidationFailure>(), reason: reason);
        }
        expect(await saleStatus(id), DocumentStatus.draft);
        expect(await count('credit_overrides'), 0);
        // the limits of 5 and 200 characters themselves are accepted
        expect(
          (await rawPostSale(
            id,
            override: CreditOverrideRequest(reason: 'y' * 200),
          )).isSuccess,
          isTrue,
        );
      },
    );

    test('an override is rolled back when the posting itself fails', () async {
      await limit(PartyType.customer, 'c1', '100');
      final short = await sale(60); // drafted while stock is plentiful
      await rawPostSale(await sale(990), override: setupOverride); // 10 left
      final r = await rawPostSale(short, override: setupOverride);
      expect(r.failureOrNull, isA<InsufficientStockFailure>());
      expect(await saleStatus(short), DocumentStatus.draft);
      // only the first (successful) posting left an override
      expect(await count('credit_overrides'), 1);
    });

    test(
      'posting twice neither duplicates the override nor the sale',
      () async {
        await limit(PartyType.customer, 'c1', '50');
        final id = await sale(10);
        expect(
          (await rawPostSale(id, override: setupOverride)).isSuccess,
          isTrue,
        );
        expect(
          (await rawPostSale(id, override: setupOverride)).isFailure,
          isTrue,
        );
        expect(await count('credit_overrides'), 1);
        expect(await balanceOf(PartyType.customer, 'c1'), inr(100));
      },
    );

    test(
      'an advance already on the balance is applied once, not twice',
      () async {
        await limit(PartyType.customer, 'c1', '100');
        await pay(500); // advance: balance -500
        final id = await sale(50); // 500 unpaid -> projected 0
        final preview = (await enforcer.preview(
          type: PartyType.customer,
          partyId: 'c1',
          unpaid: inr(500),
        )).valueOrNull!;
        expect(preview.balance, inr(-500));
        expect(preview.projected, inr(0));
        expect(preview.status, CreditStatus.ok);
        expect((await rawPostSale(id)).isSuccess, isTrue);
        expect(await balanceOf(PartyType.customer, 'c1'), inr(0));
        // a smaller advance leaves part of the sale as new credit
        await pay(200);
        final next = await sale(50); // -200 + 500 = 300 > 100
        expect(
          (await rawPostSale(next)).failureOrNull,
          isA<CreditLimitExceededFailure>(),
        );
      },
    );

    test(
      'existing outstanding plus the new credit is what is measured',
      () async {
        await limit(PartyType.customer, 'c1', '500');
        await rawPostSale(await sale(30)); // 300 owed
        expect(
          (await rawPostSale(await sale(25))).failureOrNull, // 550
          isA<CreditLimitExceededFailure>(),
        );
        expect((await rawPostSale(await sale(20))).isSuccess, isTrue); // 500
      },
    );

    test(
      'lowering the limit blocks new credit but not payments or paid sales',
      () async {
        await limit(PartyType.customer, 'c1', '1000');
        await rawPostSale(await sale(50)); // 500
        await limit(PartyType.customer, 'c1', '100');
        expect(
          await balanceOf(PartyType.customer, 'c1'),
          inr(500),
        ); // untouched
        expect(
          (await rawPostSale(await sale(1))).failureOrNull,
          isA<CreditLimitExceededFailure>(),
        );
        expect((await pay(50)).isSuccess, isTrue);
        final paid = await postSaleWith(
          await sale(1),
          plan: plan([('pm-cash', 10)]),
        );
        expect(paid.isSuccess, isTrue); // adds no unpaid amount
        expect(await balanceOf(PartyType.customer, 'c1'), inr(450));
      },
    );

    test('a limit stored in another currency fails closed', () async {
      await limit(PartyType.customer, 'c1', '100');
      await h.db.customStatement(
        "UPDATE customers SET credit_limit_currency = 'USD' WHERE id = 'c1'",
      );
      final id = await sale(1);
      final r = await rawPostSale(id, override: setupOverride);
      expect(r.failureOrNull, isA<ValidationFailure>());
      expect(await saleStatus(id), DocumentStatus.draft);
    });

    test(
      'two simultaneous sales cannot both use the same available credit',
      () async {
        await limit(PartyType.customer, 'c1', '600');
        final a = await sale(50);
        final b = await sale(50);
        final results = await Future.wait([rawPostSale(a), rawPostSale(b)]);
        expect(results.where((r) => r.isSuccess), hasLength(1));
        expect(
          results.singleWhere((r) => r.isFailure).failureOrNull,
          isA<CreditLimitExceededFailure>(),
        );
        expect(await balanceOf(PartyType.customer, 'c1'), inr(500));
      },
    );
  });

  group('split payments at posting', () {
    test(
      'cash + bank + credit: money received and receivable add up',
      () async {
        final id = await sale(300); // 3,000
        final r = await postSaleWith(
          id,
          plan: plan([('pm-cash', 500), ('pm-bank', 500)]),
        );
        expect(r.isSuccess, isTrue);
        final s = (await summary(PartyType.customer, 'c1')).valueOrNull!;
        expect(s.totalInvoiced, inr(3000));
        expect(s.totalPaid, inr(1000)); // money actually received
        expect(s.outstanding, inr(2000)); // the credit part
        expect(s.advance, inr(0));
        expect(s.openInvoices.single.outstanding, inr(2000));
        final byMethod = {for (final p in s.payments) p.methodName: p.amount};
        expect(byMethod, {'Cash': inr(500), 'Bank transfer': inr(500)});
        // credit is not a payment: no zero-value or "credit" payment exists
        expect(s.payments, hasLength(2));
        expect(await count('payments'), 2);
        expect(await count('payment_allocations'), 2);
      },
    );

    test('cash + card + credit, several methods in one invoice', () async {
      final id = await sale(100); // 1,000
      final r = await postSaleWith(
        id,
        plan: plan([('pm-cash', 100), ('pm-card', 250), ('pm-bank', 150)]),
      );
      expect(r.isSuccess, isTrue);
      expect(await balanceOf(PartyType.customer, 'c1'), inr(500));
      expect(await count('payments'), 3);
    });

    test('fully paid leaves nothing outstanding and needs no limit', () async {
      await limit(PartyType.customer, 'c1', '0');
      final id = await sale(30);
      expect(
        (await postSaleWith(id, plan: plan([('pm-cash', 300)]))).isSuccess,
        isTrue,
      );
      final s = (await summary(PartyType.customer, 'c1')).valueOrNull!;
      expect(s.outstanding, inr(0));
      expect(s.openInvoices, isEmpty);
      expect(await count('credit_overrides'), 0);
    });

    test('entirely on credit creates no payment at all', () async {
      final id = await sale(30);
      expect((await postSaleWith(id)).isSuccess, isTrue);
      expect(await count('payments'), 0);
      expect(await balanceOf(PartyType.customer, 'c1'), inr(300));
    });

    test(
      'amounts over the total, zero, negative, duplicate or blank are refused',
      () async {
        final id = await sale(30); // 300
        final bad = <PaymentPlan>[
          plan([('pm-cash', 300.01)]),
          plan([('pm-cash', 200), ('pm-bank', 100.01)]),
          plan([('pm-cash', 0)]),
          plan([('pm-cash', -5)]),
          plan([('pm-cash', 100), ('pm-cash', 100)]),
          plan([('', 100)]),
        ];
        for (final p in bad) {
          final r = await postSaleWith(id, plan: p);
          expect(r.failureOrNull, isA<ValidationFailure>());
        }
        expect(await saleStatus(id), DocumentStatus.draft);
        expect(await count('payments'), 0);
      },
    );

    test('decimal amounts add up exactly to the total', () async {
      final id = await saleAt(3, '10.05'); // 30.15
      final ok = await postSaleWith(
        id,
        plan: plan([('pm-cash', 10.10), ('pm-bank', 20.05)]),
      );
      expect(ok.isSuccess, isTrue);
      expect(await balanceOf(PartyType.customer, 'c1'), inr(0));
      final id2 = await saleAt(3, '10.05');
      final over = await postSaleWith(
        id2,
        plan: plan([('pm-cash', 10.10), ('pm-bank', 20.06)]),
      );
      expect(over.failureOrNull, isA<ValidationFailure>());
    });

    test('only the unpaid part is measured against the limit', () async {
      await limit(PartyType.customer, 'c1', '2000');
      // 3,000 with 1,000 paid: 2,000 credit is exactly the limit
      expect(
        (await postSaleWith(
          await sale(300),
          plan: plan([('pm-cash', 1000)]),
        )).isSuccess,
        isTrue,
      );
      await pay(
        2000,
        to: AllocationPlanner.oldestFirst(
          (await summary(PartyType.customer, 'c1')).valueOrNull!.openInvoices,
          inr(2000),
        ),
      );
      // one cent less paid: 2,000.01 credit is over
      final over = await postSaleWith(
        await sale(300),
        plan: plan([('pm-cash', 999.99)]),
      );
      expect(over.failureOrNull, isA<CreditLimitExceededFailure>());
    });

    test('customer with 3,000 owed and a 5,000 limit: 2,000 fits, 2,500 needs approval', () async {
      await limit(PartyType.customer, 'c1', '5000');
      await postSaleWith(await sale(300)); // 3,000 owed
      expect((await postSaleWith(await sale(200))).isSuccess, isTrue); // 5,000
      await pay(
        2000,
        to: AllocationPlanner.oldestFirst(
          (await summary(PartyType.customer, 'c1')).valueOrNull!.openInvoices,
          inr(2000),
        ),
      ); // back to 3,000
      final id = await sale(250);
      final f =
          (await postSaleWith(id)).failureOrNull! as CreditLimitExceededFailure;
      expect(f.balanceMinor, 300000);
      expect(f.increaseMinor, 250000);
      expect(f.limitMinor, 500000);
      final done = await postSaleWith(
        id,
        override: const CreditOverrideRequest(reason: 'Seasonal order'),
      );
      expect(done.isSuccess, isTrue);
      final o = (await credits.overridesOf(
        PartyType.customer,
        'c1',
      )).valueOrNull!.single;
      expect(o.projectedMinor, 550000);
      expect(await balanceOf(PartyType.customer, 'c1'), inr(5500));
    });

    test('a failing payment rolls the posting back completely', () async {
      await limit(PartyType.customer, 'c1', '10');
      final id = await sale(30);
      final stock = await count('stock_movements');
      final r = await postSaleWith(
        id,
        plan: plan([('pm-cash', 100), ('pm-nope', 50)]),
        override: setupOverride,
      );
      expect(r.isFailure, isTrue);
      expect(await saleStatus(id), DocumentStatus.draft);
      expect(await count('payments'), 0);
      expect(await count('credit_overrides'), 0);
      expect(await count('stock_movements'), stock);
    });

    test(
      'repeating the request never duplicates the sale or the money',
      () async {
        final id = await sale(30);
        final p = plan([('pm-cash', 100)]);
        expect((await postSaleWith(id, plan: p)).isSuccess, isTrue);
        expect((await postSaleWith(id, plan: p)).isFailure, isTrue);
        expect(await count('payments'), 1);
        expect(await balanceOf(PartyType.customer, 'c1'), inr(200));
      },
    );

    test('a sale without a customer cannot take payments', () async {
      final r = await saveSale(
        SalesDraftInput(
          invoiceDate: DateTime.utc(2026, 2, 1),
          lines: [
            SalesLineInput(productId: 'p1', quantity: '1', unitPrice: '10'),
          ],
        ),
      );
      final out = await postSaleWith(
        r.valueOrNull!.id,
        plan: plan([('pm-cash', 10)]),
      );
      expect(out.failureOrNull, isA<ValidationFailure>());
    });
  });

  group('settlement after credit sales', () {
    test(
      'a payment frees the credit again, advance and reversal follow',
      () async {
        await limit(PartyType.customer, 'c1', '1000');
        await postSaleWith(await sale(100)); // 1,000 on credit: at the limit
        expect(
          (await rawPostSale(await sale(1))).failureOrNull,
          isA<CreditLimitExceededFailure>(),
        );
        // customer pays 500 later: outstanding 500, available 500
        var s = (await summary(PartyType.customer, 'c1')).valueOrNull!;
        final first = (await pay(
          500,
          to: AllocationPlanner.oldestFirst(s.openInvoices, inr(500)),
        )).valueOrNull;
        s = (await summary(PartyType.customer, 'c1')).valueOrNull!;
        expect(s.outstanding, inr(500));
        expect(s.available, inr(500));
        expect((await rawPostSale(await sale(50))).isSuccess, isTrue); // 1,000
        // overpaying keeps the rest as an advance that counts once
        s = (await summary(PartyType.customer, 'c1')).valueOrNull!;
        await pay(
          1200,
          to: AllocationPlanner.oldestFirst(s.openInvoices, inr(1200)),
        );
        s = (await summary(PartyType.customer, 'c1')).valueOrNull!;
        expect(s.outstanding, inr(0));
        expect(s.advance, inr(200));
        final preview = (await enforcer.preview(
          type: PartyType.customer,
          partyId: 'c1',
          unpaid: inr(300),
        )).valueOrNull!;
        expect(preview.projected, inr(100));
        // reversing the first payment is never blocked and restores the debt
        expect(
          (await reverse(
            first.id as String,
            reason: 'Cheque bounced',
          )).isSuccess,
          isTrue,
        );
        expect(await balanceOf(PartyType.customer, 'c1'), inr(300));
        // 300 owed again, so a sale of 500 reaches 800: within the 1,000 limit
        expect((await rawPostSale(await sale(50))).isSuccess, isTrue);
      },
    );

    test(
      'a refund and a reversal never get blocked by an exceeded limit',
      () async {
        await limit(PartyType.customer, 'c1', '10');
        await postSaleWith(await sale(30), override: setupOverride); // 300
        await pay(100);
        final p = (await payments.search(
          const PaymentFilter(partyType: PartyType.customer, partyId: 'c1'),
        )).valueOrNull!.single;
        final refunded = await refund(
          RecordRefundInput(
            paymentId: p.id,
            amount: inr(20),
            refundDate: DateTime.utc(2026, 2, 11),
            reason: 'Customer changed mind',
            idempotencyKey: 'rf-over',
          ),
        );
        expect(refunded.isSuccess, isTrue);
        expect(await balanceOf(PartyType.customer, 'c1'), inr(220));
        final second = (await pay(50)).valueOrNull; // 170 owed
        expect(
          (await reverse(
            second.id as String,
            reason: 'Wrong receipt',
          )).isSuccess,
          isTrue,
        );
        expect(await balanceOf(PartyType.customer, 'c1'), inr(220));
      },
    );
  });

  group('supplier payables are enforced separately', () {
    test(
      'over the supplier limit needs an override, within it does not',
      () async {
        await limit(PartyType.supplier, 's1', '300');
        expect((await rawPostPurchase(await purchase(20))).isSuccess, isTrue);
        final id = await purchase(20); // 400 > 300
        final f =
            (await rawPostPurchase(id)).failureOrNull!
                as CreditLimitExceededFailure;
        expect(f.partyIsCustomer, isFalse);
        expect(f.partyName, 'Acme Supplies');
        expect(await purchaseStatus(id), DocumentStatus.draft);
        expect(await count('credit_overrides'), 0);
        final ok = await rawPostPurchase(
          id,
          override: const CreditOverrideRequest(reason: 'Stock for the sale'),
        );
        expect(ok.isSuccess, isTrue);
        final o = (await credits.overridesOf(
          PartyType.supplier,
          's1',
        )).valueOrNull!.single;
        expect(o.documentType, 'purchase_invoice');
        expect(o.partyIsCustomer, isFalse);
        expect(
          audit.entries.where((e) => e.action == 'credit_limit_overridden'),
          hasLength(1),
        );
      },
    );

    test(
      'exactly at the supplier limit is allowed; a zero limit means no payable',
      () async {
        await limit(PartyType.supplier, 's1', '300');
        expect((await rawPostPurchase(await purchase(30))).isSuccess, isTrue);
        await limit(PartyType.supplier, 's1', '0');
        expect(
          (await rawPostPurchase(await purchase(1))).failureOrNull,
          isA<CreditLimitExceededFailure>(),
        );
      },
    );

    test('paying at posting leaves only the unpaid part as payable', () async {
      await limit(PartyType.supplier, 's1', '300');
      final id = await purchase(40); // 400, 150 paid -> 250 payable
      final r = await postPurchaseWith(id, plan: plan([('pm-bank', 150)]));
      expect(r.isSuccess, isTrue);
      expect(await balanceOf(PartyType.supplier, 's1'), inr(250));
      expect(await count('credit_overrides'), 0);
      final s = (await summary(PartyType.supplier, 's1')).valueOrNull!;
      expect(s.totalPaid, inr(150));
      // 100 paid of the next 400 leaves 300 more payable: 550 > 300
      final over = await postPurchaseWith(
        await purchase(40),
        plan: plan([('pm-cash', 100)]),
      );
      expect(over.failureOrNull, isA<CreditLimitExceededFailure>());
    });

    test('supplier and customer limits never mix', () async {
      await limit(PartyType.customer, 'c1', '0');
      expect((await rawPostPurchase(await purchase(20))).isSuccess, isTrue);
      await limit(PartyType.supplier, 's1', '0');
      expect(
        (await rawPostSale(await sale(1))).failureOrNull,
        isA<CreditLimitExceededFailure>(),
      );
      expect(
        (await rawPostPurchase(await purchase(1))).failureOrNull,
        isA<CreditLimitExceededFailure>(),
      );
    });

    test(
      'payments to a supplier are never blocked while over the limit',
      () async {
        await limit(PartyType.supplier, 's1', '100');
        await rawPostPurchase(await purchase(40), override: setupOverride);
        expect((await pay(50, type: PartyType.supplier)).isSuccess, isTrue);
        expect(await balanceOf(PartyType.supplier, 's1'), inr(350));
      },
    );
  });

  group('PostingTermsCubit (live credit preview)', () {
    Future<PostingTermsCubit> terms(
      num total, {
      PartyType? type,
      bool mustPayInFull = false,
    }) async {
      final methods = (await DriftPaymentMethodRepository(
        h.db,
      ).list()).valueOrNull!;
      final cubit = PostingTermsCubit(
        enforcer: enforcer,
        partyType: type ?? PartyType.customer,
        partyId: (type ?? PartyType.customer) == PartyType.customer
            ? 'c1'
            : 's1',
        total: inr(total),
        methods: methods,
        mustPayInFull: mustPayInFull,
      );
      await cubit.start();
      return cubit;
    }

    test('starts with everything on credit and shows the position', () async {
      await limit(PartyType.customer, 'c1', '5000');
      await postSaleWith(await sale(300)); // 3,000 owed
      final cubit = await terms(2000);
      final s = cubit.state;
      expect(s.credit, inr(2000));
      expect(s.paid, inr(0));
      expect(s.check!.balance, inr(3000));
      expect(s.check!.available, inr(2000));
      expect(s.check!.projected, inr(5000));
      expect(s.needsOverride, isFalse); // exactly at the limit
      expect(s.canConfirm, isTrue);
      await cubit.close();
    });

    test(
      'over the limit needs a valid reason before posting is offered',
      () async {
        await limit(PartyType.customer, 'c1', '5000');
        await postSaleWith(await sale(300));
        final cubit = await terms(2500);
        expect(cubit.state.check!.overBy, inr(500));
        expect(cubit.state.needsOverride, isTrue);
        expect(cubit.state.canConfirm, isFalse);
        cubit.setReason('abc');
        expect(cubit.state.canConfirm, isFalse);
        cubit.setReason('Agreed with the owner');
        expect(cubit.state.canConfirm, isTrue);
        expect(
          cubit.state.overrideRequest.cleanReason,
          'Agreed with the owner',
        );
        await cubit.close();
      },
    );

    test('typing a payment updates credit and projected outstanding', () async {
      await limit(PartyType.customer, 'c1', '5000');
      await postSaleWith(await sale(300));
      final cubit = await terms(2500);
      final cash = 'pm-cash';
      await cubit.setAmount(cash, '500');
      expect(cubit.state.paid, inr(500));
      expect(cubit.state.credit, inr(2000));
      expect(cubit.state.check!.projected, inr(5000));
      expect(cubit.state.needsOverride, isFalse);
      expect(cubit.state.plan.lines.single.methodId, cash);
      await cubit.payFull('pm-bank');
      expect(cubit.state.credit, inr(0));
      expect(cubit.state.plan.lines.single.methodId, 'pm-bank');
      await cubit.close();
    });

    test('bad or too large amounts show a problem and block posting', () async {
      final cubit = await terms(100);
      await cubit.setAmount('pm-cash', 'abc');
      expect(cubit.state.problem, isNotNull);
      expect(cubit.state.canConfirm, isFalse);
      expect(cubit.state.credit, isNull);
      await cubit.setAmount('pm-cash', '60');
      await cubit.setAmount('pm-bank', '60.01');
      expect(cubit.state.problem, isNotNull);
      await cubit.setAmount('pm-bank', '40');
      expect(cubit.state.problem, isNull);
      expect(cubit.state.credit, inr(0));
      expect(cubit.state.canConfirm, isTrue);
      await cubit.close();
    });

    test(
      'a counter sale that must be paid in full cannot keep a rest',
      () async {
        final cubit = await terms(100, mustPayInFull: true);
        expect(cubit.state.unpaidNotAllowed, isTrue);
        expect(cubit.state.canConfirm, isFalse);
        await cubit.setAmount('pm-cash', '60');
        expect(cubit.state.canConfirm, isFalse);
        await cubit.setAmount('pm-bank', '40');
        expect(cubit.state.unpaidNotAllowed, isFalse);
        expect(cubit.state.canConfirm, isTrue);
        await cubit.close();
      },
    );

    test('a supplier uses the payable limit', () async {
      await limit(PartyType.supplier, 's1', '300');
      final cubit = await terms(400, type: PartyType.supplier);
      expect(cubit.state.needsOverride, isTrue);
      await cubit.setAmount('pm-bank', '150');
      expect(cubit.state.credit, inr(250));
      expect(cubit.state.needsOverride, isFalse);
      await cubit.close();
    });

    test('an unreadable limit fails closed', () async {
      await limit(PartyType.customer, 'c1', '100');
      await h.db.customStatement(
        "UPDATE customers SET credit_limit_currency = 'USD' WHERE id = 'c1'",
      );
      final cubit = await terms(100);
      expect(cubit.state.checkError, isNotNull);
      expect(cubit.state.canConfirm, isFalse);
      await cubit.close();
    });
  });

  group('GetCreditExposure (reports)', () {
    test('totals, available credit and parties over their limit', () async {
      final exposure = GetCreditExposure(
        parties: PartyDirectory(
          customers: customers,
          suppliers: DriftSupplierRepository(h.db, h.settings),
        ),
        balances: balances,
        limits: limits,
        settings: h.settings,
      );
      await customers.create(
        Customer(
          id: 'c2',
          name: 'Beta Stores',
          openingBalance: inr(0),
          createdAt: t0,
          updatedAt: t0,
        ),
      );
      await limit(PartyType.customer, 'c1', '1000');
      await limit(PartyType.customer, 'c2', '500');
      await postSaleWith(await sale(60)); // c1 owes 600, 400 available
      await postSaleWith(
        await sale(30, customer: 'c2'),
        override: setupOverride,
      ); // c2 owes 300, 200 available
      await postSale(
        await sale(40, customer: 'c2'),
      ); // c2 owes 700: over by 200
      final r = (await exposure(PartyType.customer)).valueOrNull!;
      expect(r.outstanding, inr(1300));
      expect(r.availableCredit, inr(400));
      expect(r.partiesWithLimit, 2);
      expect(r.overLimit.single.partyName, 'Beta Stores');
      expect(r.overLimit.single.overBy, inr(200));
      // suppliers are separate
      final s = (await exposure(PartyType.supplier)).valueOrNull!;
      expect(s.outstanding, inr(0));
      expect(s.overLimit, isEmpty);
    });
  });

  group('credit period figures (reports)', () {
    test('credit sales are the unpaid part at the sale; later payments are '
        'collections', () async {
      final repo = DriftCreditReportRepository(h.db, h.settings);
      final first = await sale(300); // 3,000
      await postSaleWith(
        first,
        plan: plan([('pm-cash', 500), ('pm-bank', 500)]),
      );
      await postSaleWith(await sale(100), plan: plan([('pm-cash', 1000)]));
      await postSaleWith(await sale(50)); // 500 entirely on credit
      // the customer pays 400 later, against the first invoice
      final open = (await summary(PartyType.customer, 'c1')).valueOrNull!;
      final firstOpen = open.openInvoices.firstWhere((i) => i.id == first);
      await pay(400, to: AllocationPlanner.oldestFirst([firstOpen], inr(400)));
      final f = (await repo.periodFigures(
        DateTime.utc(2000),
        DateTime.utc(2100),
      )).valueOrNull!;
      expect(f.invoiceCount, 3);
      expect(f.salesTotal, inr(4500));
      expect(f.creditSales, inr(2500)); // 2,000 + 0 + 500
      expect(f.collections, inr(2400)); // 500 + 500 + 1,000 + 400
      // a period without invoices
      final none = (await repo.periodFigures(
        DateTime.utc(2000),
        DateTime.utc(2001),
      )).valueOrNull!;
      expect((none.invoiceCount, none.creditSales), (0, inr(0)));
    });
  });
}
