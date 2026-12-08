import 'dart:typed_data';

import 'package:inventrix/core/errors/failure.dart';
import 'package:inventrix/core/result/result.dart';
import 'package:inventrix/features/customers/domain/entities/customer.dart';
import 'package:inventrix/features/customers/domain/repositories/walk_in_credit_policy.dart';
import 'package:inventrix/features/payments/domain/entities/payment_method.dart';
import 'package:inventrix/features/payments/domain/services/allocation_checker.dart';
import 'package:inventrix/features/payments/domain/services/invoice_ledger.dart';
import 'package:inventrix/features/payments/domain/services/party_directory.dart';
import 'package:inventrix/features/payments/domain/services/payment_plan_recorder.dart';
import 'package:inventrix/features/payments/domain/usecases/record_payment.dart';
import 'package:inventrix/features/pos/domain/entities/pos_saved_receipt.dart';
import 'package:inventrix/features/pos/domain/entities/pos_settings.dart';
import 'package:inventrix/features/pos/domain/repositories/pos_receipt_repository.dart';
import 'package:inventrix/features/pos/domain/printing/receipt_printing.dart';
import 'package:inventrix/features/pos/domain/receipt/receipt_document.dart';
import 'package:inventrix/features/pos/domain/repositories/pos_settings_repository.dart';
import 'package:inventrix/features/pos/domain/usecases/lookup_scanned_product.dart';
import 'package:inventrix/features/pos/domain/usecases/post_pos_sale.dart';
import 'package:inventrix/features/products/domain/entities/product.dart';
import 'package:inventrix/features/products/domain/entities/product_draft.dart';
import 'package:inventrix/features/products/domain/usecases/create_product.dart';
import 'package:inventrix/features/sales/domain/usecases/post_sale_with_payments.dart';
import 'package:inventrix/shared/domain/value_objects/money.dart';

import 'fakes.dart';
import 'inventory_fakes.dart';
import 'payment_fakes.dart';
import 'purchase_fakes.dart';
import 'return_fakes.dart' show NoReturns;
import 'sales_fakes.dart';

/// Walk-in credit rule that can be switched in a test.
class FakeWalkInPolicy implements WalkInCreditPolicy {
  bool allowed = false;

  @override
  Future<Result<bool>> isCreditAllowed() async => Result.success(allowed);

  @override
  Future<Result<void>> setCreditAllowed(bool value) async {
    allowed = value;
    return const Result.success(null);
  }
}

/// In-memory POS settings.
class FakePosSettingsRepository implements PosSettingsRepository {
  FakePosSettingsRepository([this.value = const PosSettings()]);

  PosSettings value;
  Failure? loadFailure;

  @override
  Future<Result<PosSettings>> load() async => loadFailure == null
      ? Result.success(value)
      : Result.failure(loadFailure!);

  @override
  Future<Result<PosSettings>> update(
    PosSettings Function(PosSettings current) change,
  ) async {
    value = change(value);
    return Result.success(value);
  }
}

/// Thermal transport that records what happens.
class FakeThermalTransport implements ThermalTransport {
  final List<Uint8List> written = [];
  int connects = 0;
  int disconnects = 0;

  /// Number of upcoming connect calls that fail.
  int failConnects = 0;

  /// Number of upcoming write calls that fail.
  int failWrites = 0;

  @override
  Future<Result<void>> connect(PrinterConfig printer) async {
    connects++;
    if (failConnects > 0) {
      failConnects--;
      return const Result.failure(
        ValidationFailure('Could not connect to the printer.'),
      );
    }
    return const Result.success(null);
  }

  /// Problem the printer reports before printing (cover open, no paper).
  Failure? notReady;

  @override
  Future<Result<void>> checkReady() async =>
      notReady == null ? const Result.success(null) : Result.failure(notReady!);

  @override
  Future<Result<void>> write(Uint8List bytes) async {
    if (failWrites > 0) {
      failWrites--;
      return const Result.failure(ValidationFailure('The printer stopped.'));
    }
    written.add(bytes);
    return const Result.success(null);
  }

  @override
  Future<void> disconnect() async => disconnects++;
}

class FakeSystemPrint implements SystemPrintGateway {
  final List<({String job, int widthMm, int size})> jobs = [];
  Failure? failure;

  @override
  Future<Result<void>> printPdf(
    Uint8List pdf, {
    required String jobName,
    required int widthMm,
  }) async {
    if (failure != null) {
      return Result.failure(failure!);
    }
    jobs.add((job: jobName, widthMm: widthMm, size: pdf.length));
    return const Result.success(null);
  }
}

class FakeReceiptPdf implements ReceiptPdfRenderer {
  ReceiptDocument? last;
  Failure? failure;

  @override
  Future<Result<Uint8List>> render(ReceiptDocument document) async {
    last = document;
    return failure == null
        ? Result.success(Uint8List.fromList([37, 80, 68, 70]))
        : Result.failure(failure!);
  }
}

/// In-memory receipt details and unpaid cart.
class FakePosReceiptRepository implements PosReceiptRepository {
  final Map<String, PosReceiptExtras> items = {};
  final List<String> order = [];
  PosCartDraft? cart;
  Failure? failure;

  @override
  Future<Result<void>> save(PosReceiptExtras extras, {int keep = 50}) async {
    if (failure != null) {
      return Result.failure(failure!);
    }
    items[extras.invoiceId] = extras;
    order
      ..remove(extras.invoiceId)
      ..insert(0, extras.invoiceId);
    while (order.length > keep) {
      items.remove(order.removeLast());
    }
    return const Result.success(null);
  }

  @override
  Future<Result<PosReceiptExtras?>> find(String invoiceId) async =>
      Result.success(items[invoiceId]);

  @override
  Future<Result<List<PosReceiptExtras>>> recent({int limit = 30}) async =>
      Result.success([for (final id in order.take(limit)) items[id]!]);

  @override
  Future<Result<PosCartDraft?>> loadCart() async => Result.success(cart);

  @override
  Future<Result<void>> saveCart(PosCartDraft draft) async {
    cart = draft.lines.isEmpty ? null : draft;
    return const Result.success(null);
  }
}

/// A till: sales fixture plus payments, the walk-in customer and the POS
/// use cases, all rolling back together.
class PosFixture extends SalesFixture {
  PosFixture() {
    payments = FakePaymentRepository();
    methods = FakePaymentMethodRepository();
    final now = clock.now();
    for (final entry in {
      'pm-cash': 'Cash',
      'pm-upi': 'UPI',
      'pm-card': 'Card',
    }.entries) {
      methods.items[entry.key] = PaymentMethod(
        id: entry.key,
        name: entry.value,
        createdAt: now,
      );
    }
    customers.items[Customer.walkInId] = Customer(
      id: Customer.walkInId,
      name: Customer.walkInName,
      openingBalance: settingsZero,
      createdAt: now,
      updatedAt: now,
    );
    final parties = PartyDirectory(
      customers: customers,
      suppliers: FakeSupplierRepository(),
    );
    final ledger = InvoiceLedger(
      sales: sales,
      purchases: FakePurchaseRepository(),
      payments: payments,
      returns: const NoReturns(),
    );
    final record = RecordPayment(
      payments: payments,
      methods: methods,
      parties: parties,
      allocations: AllocationChecker(ledger),
      settings: settings,
      sequences: sequences,
      audit: audit,
      transactions: posTx,
      ids: ids,
      clock: clock,
    );
    postWithPayments = PostSaleWithPayments(
      sales: sales,
      post: post,
      recorder: PaymentPlanRecorder(recordPayment: record, clock: clock),
      transactions: posTx,
      walkInPolicy: walkIn,
    );
    postPos = PostPosSale(
      saveDraft: saveDraft,
      post: postWithPayments,
      transactions: posTx,
      clock: clock,
    );
    lookup = LookupScannedProduct(products: products, inventory: inventory);
  }

  late final FakePaymentRepository payments;
  late final FakePaymentMethodRepository methods;
  final FakeWalkInPolicy walkIn = FakeWalkInPolicy();
  late final PostSaleWithPayments postWithPayments;
  late final PostPosSale postPos;
  late final LookupScannedProduct lookup;

  late final FakeTransactionRunner posTx = FakeTransactionRunner([
    inventory,
    audit,
    sales,
    sequences,
    payments,
  ]);

  Money get settingsZero => settings.config.zero();

  /// A product with a barcode, stocked with [stock] units.
  Future<Product> addPosProduct({
    String name = 'Soap',
    String selling = '50',
    String? barcode,
    String sku = '',
    String? taxRateId,
    bool inclusive = false,
    String stock = '10',
  }) async {
    final result =
        await CreateProduct(
          validator: validator,
          products: products,
          ids: ids,
          clock: clock,
        )(
          ProductDraft(
            name: name,
            unitId: 'pcs',
            sku: sku,
            barcode: barcode ?? '',
            sellingPrice: selling,
            taxRateId: taxRateId,
            priceIncludesTax: inclusive,
          ),
        );
    final product = result.valueOrNull!;
    if (stock != '0') {
      await stockUp(product.id, stock);
    }
    return product;
  }
}
