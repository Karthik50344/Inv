import 'package:inventrix/core/errors/failure.dart';
import 'package:inventrix/core/services/clock.dart';
import 'package:inventrix/features/payments/domain/entities/party_type.dart';
import 'package:inventrix/features/payments/domain/entities/payment.dart';
import 'package:inventrix/features/payments/domain/entities/payment_inputs.dart';
import 'package:inventrix/features/payments/domain/entities/payment_plan.dart';
import 'package:inventrix/features/payments/domain/usecases/record_payment.dart';
import 'package:inventrix/shared/domain/value_objects/money.dart';

/// Records the payments of a [PaymentPlan] against one just-posted invoice,
/// one ordinary payment per line (`RecordPayment`: allocation validation,
/// idempotency, audit and numbering are unchanged).
///
/// It must be called inside the posting transaction: any failure throws a
/// [FailureException] so the posting rolls back with it.
final class PaymentPlanRecorder {
  /// Creates the recorder.
  const PaymentPlanRecorder({
    required RecordPayment recordPayment,
    required Clock clock,
  }) : _record = recordPayment,
       _clock = clock;

  final RecordPayment _record;
  final Clock _clock;

  /// Records every line of [plan] and returns the payments.
  ///
  /// [keyPrefix] makes the payment keys stable per invoice
  /// (`<prefix>-<n>`), so repeating the request never duplicates money.
  Future<List<Payment>> record({
    required PartyType partyType,
    required String partyId,
    required String invoiceId,
    required String invoiceLabel,
    required PaymentPlan plan,
    required String keyPrefix,
  }) async {
    final now = _clock.now();
    final date = DateTime.utc(now.year, now.month, now.day);
    final recorded = <Payment>[];
    for (var i = 0; i < plan.lines.length; i++) {
      final line = plan.lines[i];
      final payment = (await _record(
        RecordPaymentInput(
          partyType: partyType,
          partyId: partyId,
          methodId: line.methodId,
          amount: line.amount,
          paymentDate: date,
          idempotencyKey: '$keyPrefix-$i',
          allocations: [
            AllocationRequest(invoiceId: invoiceId, amount: line.amount),
          ],
          reference: line.reference,
          notes: 'Paid at posting of $invoiceLabel',
        ),
      )).getOrThrow();
      // The whole amount must have settled this invoice; anything else
      // would leave an unallocated advance the user did not ask for.
      final allocated = payment.allocations.fold<Money>(
        line.amount - line.amount,
        (sum, a) => sum + a.amount,
      );
      if (allocated != line.amount) {
        throw const FailureException(
          ValidationFailure(
            'The payment could not be applied to the invoice in full.',
          ),
        );
      }
      recorded.add(payment);
    }
    return recorded;
  }
}
