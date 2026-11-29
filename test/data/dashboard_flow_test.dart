import 'package:flutter_test/flutter_test.dart';
import 'package:inventrix/core/database/drift_transaction_runner.dart';
import 'package:inventrix/features/customers/data/repositories/drift_customer_repository.dart';
import 'package:inventrix/features/dashboard/domain/usecases/get_party_dues.dart';
import 'package:inventrix/features/payments/data/repositories/drift_payment_method_repository.dart';
import 'package:inventrix/features/payments/data/repositories/drift_payment_repository.dart';
import 'package:inventrix/features/payments/domain/entities/party_type.dart';
import 'package:inventrix/features/payments/domain/entities/payment_inputs.dart';
import 'package:inventrix/features/payments/domain/services/allocation_checker.dart';
import 'package:inventrix/features/payments/domain/services/invoice_ledger.dart';
import 'package:inventrix/features/payments/domain/services/party_directory.dart';
import 'package:inventrix/features/payments/domain/usecases/get_party_balance.dart';
import 'package:inventrix/features/payments/domain/usecases/record_payment.dart';
import 'package:inventrix/features/purchases/data/repositories/drift_purchase_repository.dart';
import 'package:inventrix/features/reports/data/repositories/drift_report_repository.dart';
import 'package:inventrix/features/returns/data/repositories/drift_return_repository.dart';
import 'package:inventrix/features/sales/data/repositories/drift_sales_repository.dart';
import 'package:inventrix/features/suppliers/data/repositories/drift_supplier_repository.dart';
import 'package:inventrix/shared/data/drift_audit_log_repository.dart';
import 'package:inventrix/shared/data/drift_document_sequence_repository.dart';
import 'package:inventrix/shared/domain/value_objects/money.dart';

import '../core/database/database_test_helpers.dart';
import '../support/fakes.dart';
import 'data_test_support.dart';

/// Dashboard dues on a real in-memory SQLite database: several customers and
/// suppliers with paid, partly paid, unpaid, overdue and not-posted
/// invoices. (Written without a Flutter SDK: not yet executed.)
void main() {
  late DataHarness h;
  late DriftReportRepository reports;
  late GetPartyDues dues;
  late RecordPayment record;
  var keys = 0;

  Money inr(String t) =>
      Money.tryParse(t, currencyCode: 'INR', decimalPlaces: 2)!;

  int day(int y, int m, int d) => DateTime.utc(y, m, d).millisecondsSinceEpoch;

  // The fake clock starts on 2026-01-01.
  final overdue = day(2025, 12, 1);
  final later = day(2026, 2, 1);

  Future<void> sale(String id, String total, {String? cust, int? due}) async {
    await insertSalesInvoice(
      h.db,
      id,
      customerId: cust,
      status: 'posted',
      number: 'INV-$id',
      postedAt: 5,
      totalMinor: inr(total).minorUnits,
      netMinor: inr(total).minorUnits,
      taxMinor: 0,
    );
    if (due != null) {
      await h.db.customStatement(
        'UPDATE sales_invoices SET due_date = ? WHERE id = ?',
        [due, id],
      );
    }
  }

  Future<void> purchase(
    String id,
    String total, {
    String supplier = 's1',
    int? due,
    String status = 'posted',
  }) async {
    await insertPurchaseInvoice(
      h.db,
      id,
      supplierId: supplier,
      status: status,
      number: status == 'draft' ? null : 'BILL-$id',
      postedAt: status == 'draft' ? null : 5,
      voidedAt: status == 'voided' ? 6 : null,
      voidReason: status == 'voided' ? 'test' : null,
      totalMinor: inr(total).minorUnits,
      netMinor: inr(total).minorUnits,
      taxMinor: 0,
    );
    if (due != null) {
      await h.db.customStatement(
        'UPDATE purchase_invoices SET due_date = ? WHERE id = ?',
        [due, id],
      );
    }
  }

  Future<void> pay(
    PartyType type,
    String partyId,
    String invoiceId,
    String amount,
  ) async {
    final r = await record(
      RecordPaymentInput(
        partyType: type,
        partyId: partyId,
        methodId: 'pm-cash',
        amount: inr(amount),
        paymentDate: DateTime.utc(2025, 12, 20),
        idempotencyKey: 'dash-${++keys}',
        allocations: [
          AllocationRequest(invoiceId: invoiceId, amount: inr(amount)),
        ],
      ),
    );
    expect(r.isSuccess, isTrue, reason: '$r');
  }

  setUp(() async {
    h = DataHarness();
    await h.db.initialize();
    final customers = DriftCustomerRepository(h.db, h.settings);
    final suppliers = DriftSupplierRepository(h.db, h.settings);
    final sales = DriftSalesRepository(h.db, h.settings);
    final purchases = DriftPurchaseRepository(h.db, h.settings);
    final payments = DriftPaymentRepository(h.db);
    final parties = PartyDirectory(customers: customers, suppliers: suppliers);
    final returns = DriftReturnRepository(h.db);
    final ledger = InvoiceLedger(
      sales: sales,
      purchases: purchases,
      payments: payments,
      returns: returns,
    );
    final clock = FakeClock();
    record = RecordPayment(
      payments: payments,
      methods: DriftPaymentMethodRepository(h.db),
      parties: parties,
      allocations: AllocationChecker(ledger),
      settings: h.settings,
      sequences: DriftDocumentSequenceRepository(h.db),
      audit: DriftAuditLogRepository(h.db),
      transactions: DriftTransactionRunner(h.db),
      ids: SequentialIds(),
      clock: clock,
    );
    dues = GetPartyDues(
      parties: parties,
      balances: GetPartyBalance(
        parties: parties,
        sales: sales,
        purchases: purchases,
        payments: payments,
        returns: returns,
        settings: h.settings,
      ),
      ledger: ledger,
      settings: h.settings,
      clock: clock,
    );
    reports = DriftReportRepository(h.db, h.settings);
    for (final id in ['c1', 'c2', 'c3']) {
      await insertCustomer(h.db, id);
    }
    for (final id in ['s1', 's2']) {
      await insertSupplier(h.db, id);
    }
  });

  tearDown(() async => h.close());

  test('customers: paid, partly paid, unpaid and overdue', () async {
    await sale('a', '1000', cust: 'c1', due: overdue); // part paid + overdue
    await sale('b', '500', cust: 'c2', due: later); // fully paid
    await sale('c', '300', cust: 'c3'); // unpaid, no due date
    await sale('d', '200', cust: 'c1', due: later); // unpaid, not due
    await pay(PartyType.customer, 'c1', 'a', '400');
    await pay(PartyType.customer, 'c2', 'b', '500');

    final d = (await dues(PartyType.customer)).getOrThrow();
    expect(d.outstanding, inr('1100'));
    expect(d.partyCount, 2);
    expect(d.openInvoiceCount, 3);
    expect(d.partlyPaidInvoiceCount, 1);
    expect(d.partlyPaidOutstanding, inr('600'));
    expect(d.overdue, inr('600'));
    expect(d.overdueInvoiceCount, 1);
  });

  test('suppliers: the remaining amount of a partly paid bill', () async {
    await purchase('p1', '2000', due: overdue);
    await purchase('p2', '750', supplier: 's2', due: later);
    await purchase('p3', '100', supplier: 's2', status: 'voided');
    await pay(PartyType.supplier, 's1', 'p1', '500');

    final d = (await dues(PartyType.supplier)).getOrThrow();
    expect(d.outstanding, inr('2250')); // 1500 + 750; voided bill ignored
    expect(d.partyCount, 2);
    expect(d.partlyPaidInvoiceCount, 1);
    expect(d.partlyPaidOutstanding, inr('1500'));
    expect(d.overdue, inr('1500'));
  });

  test('walk-in sales without a customer are not receivable', () async {
    await sale('w', '999'); // customer_id is NULL
    final d = (await dues(PartyType.customer)).getOrThrow();
    expect(d.outstanding.isZero, isTrue);
  });

  test('pending documents count drafts and approval steps only', () async {
    await insertSalesInvoice(h.db, 'draft1', customerId: 'c1');
    await insertSalesInvoice(
      h.db,
      'appr1',
      customerId: 'c1',
      status: 'approved',
    );
    await insertSalesInvoice(
      h.db,
      'canc1',
      customerId: 'c1',
      status: 'cancelled',
    );
    await sale('posted1', '100', cust: 'c1');
    await purchase('pd', '100', status: 'draft');
    await purchase('pv', '100', status: 'voided');

    final p = (await reports.pendingDocuments()).getOrThrow();
    expect(p.sales, 2);
    expect(p.purchases, 1);
  });
}
