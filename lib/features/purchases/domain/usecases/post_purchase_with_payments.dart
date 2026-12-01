import 'package:inventrix/core/errors/failure.dart';
import 'package:inventrix/core/result/result.dart';
import 'package:inventrix/core/services/transaction_runner.dart';
import 'package:inventrix/features/credit/domain/entities/credit_override.dart';
import 'package:inventrix/features/payments/domain/entities/party_type.dart';
import 'package:inventrix/features/payments/domain/entities/payment_plan.dart';
import 'package:inventrix/features/payments/domain/services/payment_plan_recorder.dart';
import 'package:inventrix/features/purchases/domain/entities/purchase_invoice.dart';
import 'package:inventrix/features/purchases/domain/repositories/purchase_repository.dart';
import 'package:inventrix/features/purchases/domain/usecases/post_purchase.dart';

/// Posts a purchase and pays the supplier what was chosen at posting (any
/// mix of payment methods) in the same transaction.
///
/// What is not paid stays **payable**: no payment row is created for it. The
/// supplier's limit (the most we agree to owe) is checked on the unpaid part
/// by [PostPurchase]; going over it needs [override]. Everything is atomic.
final class PostPurchaseWithPayments {
  /// Creates the use case.
  const PostPurchaseWithPayments({
    required PurchaseRepository purchases,
    required PostPurchase post,
    required PaymentPlanRecorder recorder,
    required TransactionRunner transactions,
  }) : _purchases = purchases,
       _post = post,
       _recorder = recorder,
       _transactions = transactions;

  final PurchaseRepository _purchases;
  final PostPurchase _post;
  final PaymentPlanRecorder _recorder;
  final TransactionRunner _transactions;

  /// Posts purchase [id] with [plan]; an empty plan leaves the whole
  /// purchase payable.
  Future<Result<PurchaseInvoice>> call(
    String id, {
    PaymentPlan plan = PaymentPlan.none,
    CreditOverrideRequest? override,
  }) => _transactions.runResult(() async {
    final invoice = (await _purchases.getById(id)).getOrThrow();
    final total = invoice.totals.total;
    final problem = plan.problemFor(total);
    if (problem != null) {
      throw FailureException(
        ValidationFailure(problem, fieldErrors: {'payment': problem}),
      );
    }

    final posted = (await _post(
      id,
      paidAtPosting: plan.paidTotal(total),
      override: override,
    )).getOrThrow();

    if (!plan.isEmpty) {
      await _recorder.record(
        partyType: PartyType.supplier,
        partyId: invoice.supplierId,
        invoiceId: id,
        invoiceLabel: posted.displayNumber,
        plan: plan,
        keyPrefix: 'purchase-$id-pay',
      );
    }
    return (await _purchases.getById(id)).getOrThrow();
  });
}
