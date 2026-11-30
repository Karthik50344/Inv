import 'package:material_ui/material_ui.dart';
import 'package:inventrix/app/theme/app_spacing.dart';
import 'package:inventrix/core/formatters/money_formatter.dart';
import 'package:inventrix/features/credit/domain/entities/credit_check.dart';
import 'package:inventrix/features/payments/domain/entities/party_type.dart';
import 'package:inventrix/shared/presentation/widgets/app_card.dart';
import 'package:inventrix/shared/presentation/widgets/app_tone.dart';

/// Warns, when a payment is entered or recorded, that what is still owed
/// after it is over (or close to) the credit limit.
///
/// Shows nothing when there is no limit or plenty of room. It is only a
/// warning: the payment itself is never blocked.
class CreditAfterPaymentBanner extends StatelessWidget {
  /// Creates the banner.
  const CreditAfterPaymentBanner({required this.check, super.key});

  /// The balance after the payment, compared with the limit.
  final CreditCheck? check;

  @override
  Widget build(BuildContext context) {
    final check = this.check;
    if (check == null ||
        (check.status != CreditStatus.warning &&
            check.status != CreditStatus.exceeded)) {
      return const SizedBox.shrink();
    }
    const formatter = MoneyFormatter();
    final exceeded = check.status == CreditStatus.exceeded;
    final customer = check.partyType == PartyType.customer;
    final owed = formatter.format(check.projected);
    final limit = formatter.format(check.limit!);
    final text = exceeded
        ? (customer
              ? '${check.partyName} would still owe $owed after this '
                    'payment, over the credit limit of $limit by '
                    '${formatter.format(check.overBy)}.'
              : 'We would still owe ${check.partyName} $owed after this '
                    'payment, over the credit limit of $limit by '
                    '${formatter.format(check.overBy)}.')
        : (customer
              ? '${check.partyName} would still owe $owed after this '
                    'payment, close to the credit limit of $limit.'
              : 'We would still owe ${check.partyName} $owed after this '
                    'payment, close to the credit limit of $limit.');
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.s12),
      child: AppCard(
        key: const Key('credit_after_payment_banner'),
        tone: exceeded ? AppTone.danger : AppTone.warning,
        child: Text(text),
      ),
    );
  }
}
