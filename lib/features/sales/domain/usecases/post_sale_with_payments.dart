import 'package:inventrix/core/errors/failure.dart';
import 'package:inventrix/core/result/result.dart';
import 'package:inventrix/core/services/transaction_runner.dart';
import 'package:inventrix/features/credit/domain/entities/credit_override.dart';
import 'package:inventrix/features/customers/domain/entities/customer.dart';
import 'package:inventrix/features/payments/domain/entities/party_type.dart';
import 'package:inventrix/features/payments/domain/entities/payment_plan.dart';
import 'package:inventrix/features/payments/domain/services/payment_plan_recorder.dart';
import 'package:inventrix/features/sales/domain/entities/sales_invoice.dart';
import 'package:inventrix/features/sales/domain/repositories/sales_repository.dart';
import 'package:inventrix/features/sales/domain/usecases/post_sale.dart';

/// Posts a sale to a registered customer and takes the payments chosen at
/// billing (any mix of cash, UPI, card, ...) in the same transaction.
///
/// What the payments do not cover is **credit (pay later)**. It is not a
/// payment: no payment, method or zero-value row is created for it. The
/// unpaid amount is simply the invoice's existing receivable, so
/// `paid + credit = total` by construction.
///
/// Inside one transaction: the plan is validated, [PostSale] checks the
/// credit limit on the unpaid part (an over-limit sale needs [override]),
/// posts the sale, and every payment is recorded and allocated to it. If any
/// step fails nothing is written. Counter sales to the built-in walk-in
/// customer keep their own flow (`PostWalkInSale`).
final class PostSaleWithPayments {
  /// Creates the use case.
  const PostSaleWithPayments({
    required SalesRepository sales,
    required PostSale post,
    required PaymentPlanRecorder recorder,
    required TransactionRunner transactions,
  }) : _sales = sales,
       _post = post,
       _recorder = recorder,
       _transactions = transactions;

  final SalesRepository _sales;
  final PostSale _post;
  final PaymentPlanRecorder _recorder;
  final TransactionRunner _transactions;

  /// Posts sale [id] with [plan]; an empty plan puts the whole sale on
  /// credit.
  Future<Result<SalesInvoice>> call(
    String id, {
    PaymentPlan plan = PaymentPlan.none,
    CreditOverrideRequest? override,
  }) => _transactions.runResult(() async {
    final invoice = (await _sales.getById(id)).getOrThrow();
    final customerId = invoice.customerId;
    if (customerId == Customer.walkInId) {
      throw const FailureException(
        ValidationFailure(
          'Counter sales to the walk-in customer are posted from the '
          'counter payment dialog.',
        ),
      );
    }
    final total = invoice.totals.total;
    final problem = plan.problemFor(total);
    if (problem != null) {
      throw FailureException(
        ValidationFailure(problem, fieldErrors: {'payment': problem}),
      );
    }
    if (customerId == null && !plan.isEmpty) {
      throw const FailureException(
        ValidationFailure('This sale has no customer to take payments for.'),
      );
    }

    final posted = (await _post(
      id,
      paidAtPosting: plan.paidTotal(total),
      override: override,
    )).getOrThrow();

    if (customerId != null && !plan.isEmpty) {
      await _recorder.record(
        partyType: PartyType.customer,
        partyId: customerId,
        invoiceId: id,
        invoiceLabel: posted.displayNumber,
        plan: plan,
        keyPrefix: 'sale-$id-pay',
      );
    }
    return (await _sales.getById(id)).getOrThrow();
  });
}
