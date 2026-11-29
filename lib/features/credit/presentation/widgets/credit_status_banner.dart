import 'package:inventrix/app/theme/app_spacing.dart';
import 'package:inventrix/core/formatters/money_formatter.dart';
import 'package:inventrix/features/credit/domain/entities/credit_check.dart';
import 'package:inventrix/features/payments/domain/entities/party_type.dart';
import 'package:inventrix/shared/presentation/widgets/app_card.dart';
import 'package:inventrix/shared/presentation/widgets/app_tone.dart';
import 'package:material_ui/material_ui.dart';

/// Warns before posting that a sale or purchase is close to, or over, the
/// credit limit. Shows nothing when there is no limit or plenty of room.
class CreditStatusBanner extends StatelessWidget {
  /// Creates the banner.
  const CreditStatusBanner({required this.check, super.key});

  /// The preview of the document being posted.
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
    final who = check.partyType == PartyType.customer
        ? check.partyName
        : 'We would owe ${check.partyName}';
    final text = exceeded
        ? 'Over the credit limit by ${formatter.format(check.overBy)}. '
              'Posting needs an override with a reason.'
        : 'Close to the credit limit: after this document '
              '${formatter.format(check.availableAfter!)} of '
              '${formatter.format(check.limit!)} remains.';
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.s12),
      child: AppCard(
        key: const Key('credit_status_banner'),
        tone: exceeded ? AppTone.danger : AppTone.warning,
        child: Text(
          check.partyType == PartyType.customer ? '$who: $text' : '$who. $text',
        ),
      ),
    );
  }
}
