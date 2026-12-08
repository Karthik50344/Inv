import 'package:inventrix/core/result/result.dart';
import 'package:inventrix/core/services/clock.dart';
import 'package:inventrix/core/services/transaction_runner.dart';
import 'package:inventrix/features/credit/domain/entities/credit_override.dart';
import 'package:inventrix/features/payments/domain/entities/payment_plan.dart';
import 'package:inventrix/features/sales/domain/entities/sales_input.dart';
import 'package:inventrix/features/sales/domain/entities/sales_invoice.dart';
import 'package:inventrix/features/sales/domain/usecases/post_sale_with_payments.dart';
import 'package:inventrix/features/sales/domain/usecases/save_sales_draft.dart';

/// Rings up a POS cart: creates the sale and posts it with its payments as
/// **one** transaction.
///
/// It reuses the existing sales workflow and adds no accounting of its own:
/// [SaveSalesDraft] validates every line (product, price, discount, tax,
/// stock) and [PostSaleWithPayments] numbers the invoice, takes the stock
/// out, checks the credit limit, records the payments and writes the audit
/// entries. Because both run inside one outer transaction a failure at any
/// step (out of stock, credit limit, payment rule, database error) leaves
/// nothing behind: no half-finished draft, no stock movement, no payment.
///
/// The payment [plan] holds what *settles the invoice*; change given back
/// to the customer is never part of it.
final class PostPosSale {
  /// Creates the use case.
  const PostPosSale({
    required SaveSalesDraft saveDraft,
    required PostSaleWithPayments post,
    required TransactionRunner transactions,
    required Clock clock,
  }) : _saveDraft = saveDraft,
       _post = post,
       _transactions = transactions,
       _clock = clock;

  final SaveSalesDraft _saveDraft;
  final PostSaleWithPayments _post;
  final TransactionRunner _transactions;
  final Clock _clock;

  /// Saves and posts a sale of [lines]. [customerId] `null` is a walk-in
  /// sale. [override] approves going over a registered customer's credit
  /// limit.
  Future<Result<SalesInvoice>> call({
    required List<SalesLineInput> lines,
    required PaymentPlan plan,
    String? customerId,
    CreditOverrideRequest? override,
    String notes = '',
  }) => _transactions.runResult(() async {
    final now = _clock.now();
    final draft = (await _saveDraft(
      SalesDraftInput(
        customerId: customerId,
        invoiceDate: DateTime.utc(now.year, now.month, now.day),
        notes: notes,
        lines: lines,
      ),
    )).getOrThrow();
    return (await _post(draft.id, plan: plan, override: override)).getOrThrow();
  });
}
