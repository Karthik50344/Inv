import 'package:inventrix/core/errors/failure.dart';
import 'package:inventrix/core/result/result.dart';
import 'package:inventrix/core/services/clock.dart';
import 'package:inventrix/core/services/transaction_runner.dart';
import 'package:inventrix/features/credit/domain/entities/credit_override.dart';
import 'package:inventrix/features/customers/domain/entities/customer.dart';
import 'package:inventrix/features/customers/domain/repositories/walk_in_credit_policy.dart';
import 'package:inventrix/features/payments/domain/entities/party_type.dart';
import 'package:inventrix/features/payments/domain/entities/payment_inputs.dart';
import 'package:inventrix/features/payments/domain/usecases/record_payment.dart';
import 'package:inventrix/features/sales/domain/entities/sales_invoice.dart';
import 'package:inventrix/features/sales/domain/repositories/sales_repository.dart';
import 'package:inventrix/features/sales/domain/usecases/post_sale.dart';

/// Posts a sale and, for the built-in walk-in customer, takes the payment at
/// the same moment, all in one transaction.
///
/// A counter sale is paid when it is posted: the posting and one payment
/// for the whole total (with the chosen payment method, allocated to the
/// invoice) either both happen or neither does. So no unidentified balance
/// is left on the walk-in account.
///
/// Only when the business explicitly allows credit sales to the walk-in
/// customer (`WalkInCreditPolicy`) may the sale be posted without a payment
/// method; its total then stays outstanding on the walk-in account.
///
/// Sales to every other customer are posted exactly as `PostSale` does.
final class PostWalkInSale {
  /// Creates the use case.
  const PostWalkInSale({
    required SalesRepository sales,
    required PostSale post,
    required RecordPayment recordPayment,
    required WalkInCreditPolicy policy,
    required TransactionRunner transactions,
    required Clock clock,
  }) : _sales = sales,
       _post = post,
       _record = recordPayment,
       _policy = policy,
       _transactions = transactions,
       _clock = clock;

  final SalesRepository _sales;
  final PostSale _post;
  final RecordPayment _record;
  final WalkInCreditPolicy _policy;
  final TransactionRunner _transactions;
  final Clock _clock;

  /// Posts sale [id]. For a walk-in sale, [paymentMethodId] is the method
  /// the customer paid with; leave it `null` only to sell on credit. A paid
  /// counter sale leaves nothing unpaid, so the credit limit only matters
  /// for a credit sale, which [override] may approve.
  Future<Result<SalesInvoice>> call(
    String id, {
    String? paymentMethodId,
    CreditOverrideRequest? override,
  }) => _transactions.runResult(() async {
    final invoice = (await _sales.getById(id)).getOrThrow();
    if (invoice.customerId != Customer.walkInId) {
      return (await _post(id, override: override)).getOrThrow();
    }

    final methodId = paymentMethodId?.trim() ?? '';
    if (methodId.isEmpty) {
      final creditAllowed = (await _policy.isCreditAllowed()).getOrThrow();
      if (!creditAllowed) {
        const message =
            'Choose how the customer paid. Sales to the walk-in customer '
            'are paid at the counter.';
        throw const FailureException(
          ValidationFailure(
            message,
            fieldErrors: {'paymentMethod': message},
          ),
        );
      }
    }

    final saleTotal = invoice.totals.total;
    final posted = (await _post(
      id,
      paidAtPosting: methodId.isNotEmpty ? saleTotal : saleTotal - saleTotal,
      override: override,
    )).getOrThrow();
    final total = posted.totals.total;
    if (methodId.isNotEmpty && total.isPositive) {
      final now = _clock.now();
      (await _record(
        RecordPaymentInput(
          partyType: PartyType.customer,
          partyId: Customer.walkInId,
          methodId: methodId,
          amount: total,
          paymentDate: DateTime.utc(now.year, now.month, now.day),
          // One counter payment per sale, however often this is retried.
          idempotencyKey: 'walk-in-sale-$id',
          allocations: [AllocationRequest(invoiceId: id, amount: total)],
          notes: 'Counter sale ${posted.displayNumber}',
        ),
      )).getOrThrow();
    }
    return posted;
  });
}
