import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:inventrix/app/theme/app_spacing.dart';
import 'package:inventrix/app/theme/app_theme_extensions.dart';
import 'package:inventrix/core/formatters/money_formatter.dart';
import 'package:inventrix/features/credit/domain/entities/effective_credit_limit.dart';
import 'package:inventrix/features/credit/domain/entities/party_credit_summary.dart';
import 'package:inventrix/features/credit/presentation/bloc/party_credit_cubit.dart';
import 'package:inventrix/features/credit/presentation/widgets/credit_dialogs.dart';
import 'package:inventrix/features/payments/domain/entities/party_type.dart';
import 'package:inventrix/features/payments/domain/entities/payment_kind.dart';
import 'package:inventrix/features/sales/presentation/widgets/date_text.dart';
import 'package:inventrix/shared/presentation/view_status.dart';
import 'package:inventrix/shared/presentation/widgets/app_button.dart';
import 'package:inventrix/shared/presentation/widgets/app_card.dart';
import 'package:inventrix/shared/presentation/widgets/app_tone.dart';
import 'package:material_ui/material_ui.dart';

/// Credit limit, available credit, outstanding, overdue and advance of a
/// customer or supplier, with the open invoices, the payment history and
/// the limit overrides.
///
/// Needs a [PartyCreditCubit] above it in the tree.
class PartyCreditCard extends StatelessWidget {
  /// Creates the card.
  const PartyCreditCard({required this.type, required this.partyId, super.key});

  /// Customer or supplier.
  final PartyType type;

  /// The party's id.
  final String partyId;

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<PartyCreditCubit, PartyCreditState>(
      listenWhen: (previous, current) =>
          current.message != null &&
          current.status == ViewStatus.loaded &&
          current.message != previous.message,
      listener: (context, state) =>
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(state.message!))),
      builder: (context, state) {
        final summary = state.summary;
        if (state.status == ViewStatus.failure) {
          return AppCard(
            tone: AppTone.danger,
            child: Row(
              children: [
                Expanded(
                  child: Text(state.message ?? 'Could not load the credit.'),
                ),
                AppButton(
                  label: 'Retry',
                  variant: AppButtonVariant.text,
                  size: AppButtonSize.small,
                  onPressed: () =>
                      context.read<PartyCreditCubit>().load(type, partyId),
                ),
              ],
            ),
          );
        }
        if (summary == null) {
          return const Padding(
            padding: EdgeInsets.all(AppSpacing.s16),
            child: LinearProgressIndicator(),
          );
        }
        return _Body(type: type, state: state, summary: summary);
      },
    );
  }
}

class _Body extends StatelessWidget {
  const _Body({required this.type, required this.state, required this.summary});

  final PartyType type;
  final PartyCreditState state;
  final PartyCreditSummary summary;

  @override
  Widget build(BuildContext context) {
    const formatter = MoneyFormatter();
    final theme = Theme.of(context);
    final tokens = context.appColors;
    final isCustomer = type == PartyType.customer;
    final limit = summary.limit;
    final available = summary.available;
    Widget row(String label, String value, {Key? key, bool danger = false}) =>
        Padding(
          key: key,
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  label,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: tokens.textSecondary,
                  ),
                ),
              ),
              Text(
                value,
                style: context.appText.financialSmall.copyWith(
                  color: danger ? theme.colorScheme.error : null,
                ),
              ),
            ],
          ),
        );
    return AppCard(
      key: const Key('party_credit_card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Credit', style: theme.textTheme.titleSmall),
          AppSpacing.gap8,
          if (summary.isOverLimit)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.s8),
              child: Text(
                isCustomer
                    ? 'Over the credit limit by '
                          '${formatter.format(summary.overLimitBy)}. New sales '
                          'need an override until the balance is paid down.'
                    : 'Over the credit limit by '
                          '${formatter.format(summary.overLimitBy)}. New '
                          'purchases need an override until we pay down.',
                key: const Key('credit_over_limit'),
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.error,
                ),
              ),
            ),
          row(
            isCustomer ? 'Credit limit' : 'Credit limit (most we may owe)',
            switch (summary.limitSource) {
              CreditLimitSource.unlimited => 'Unlimited',
              CreditLimitSource.defaultLimit =>
                '${formatter.format(limit!)} (default)',
              _ => limit == null ? 'No limit' : formatter.format(limit),
            },
            key: const Key('credit_limit'),
          ),
          if (available != null)
            row(
              'Available credit',
              formatter.format(available),
              key: const Key('credit_available'),
            ),
          row(
            isCustomer ? 'Total invoiced' : 'Total purchased',
            formatter.format(summary.totalInvoiced),
          ),
          row(
            isCustomer ? 'Total paid' : 'Total paid to supplier',
            formatter.format(summary.totalPaid),
          ),
          row(
            isCustomer ? 'Outstanding' : 'Outstanding payable',
            formatter.format(summary.outstanding),
            key: const Key('credit_outstanding'),
          ),
          row(
            'Overdue',
            formatter.format(summary.overdue),
            key: const Key('credit_overdue'),
            danger: summary.overdue.isPositive,
          ),
          if (summary.advance.isPositive)
            row(
              'Advance payment held',
              formatter.format(summary.advance),
              key: const Key('credit_advance'),
            ),
          AppSpacing.gap8,
          Align(
            alignment: Alignment.centerLeft,
            child: AppButton(
              key: const Key('set_credit_limit'),
              label: summary.limitSource == CreditLimitSource.none
                  ? 'Set credit limit'
                  : 'Change credit limit',
              variant: AppButtonVariant.outlined,
              size: AppButtonSize.small,
              onPressed: state.busy
                  ? null
                  : () async {
                      final cubit = context.read<PartyCreditCubit>();
                      final choice = await showCreditLimitDialog(
                        context,
                        title: 'Credit limit',
                        explanation: isCustomer
                            ? 'The most this customer may owe us. Sales that '
                                  'would take them over it are blocked unless '
                                  'you override with a reason. Existing '
                                  'invoices are not changed.'
                            : 'The most we agree to owe this supplier. '
                                  'Purchases that would take us over it are '
                                  'blocked unless you override with a reason. '
                                  'Existing invoices are not changed.',
                        initialMode: switch (summary.limitSource) {
                          CreditLimitSource.own => CreditLimitMode.custom,
                          CreditLimitSource.unlimited =>
                            CreditLimitMode.unlimited,
                          _ => CreditLimitMode.useDefault,
                        },
                        defaultLabel:
                            summary.limitSource == CreditLimitSource.defaultLimit
                            ? formatter.format(limit!)
                            : null,
                        initial: summary.limitSource == CreditLimitSource.own
                            ? limit!.toPlainString()
                            : '',
                      );
                      if (choice != null) {
                        await cubit.saveMode(choice.mode, amount: choice.amount);
                      }
                    },
            ),
          ),
          if (summary.openInvoices.isNotEmpty)
            ExpansionTile(
              key: const Key('credit_open_invoices'),
              tilePadding: EdgeInsets.zero,
              title: Text(
                'Outstanding invoices (${summary.openInvoices.length})',
              ),
              children: [
                for (final invoice in summary.openInvoices)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(invoice.displayNumber),
                    subtitle: Text(
                      invoice.dueDate == null
                          ? formatDocumentDate(invoice.invoiceDate)
                          : 'Due ${formatDocumentDate(invoice.dueDate!)}',
                    ),
                    trailing: Text(formatter.format(invoice.outstanding)),
                  ),
              ],
            ),
          if (summary.payments.isNotEmpty)
            ExpansionTile(
              key: const Key('credit_payment_history'),
              tilePadding: EdgeInsets.zero,
              title: Text('Payment history (${summary.payments.length})'),
              children: [
                for (final payment in summary.payments)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      '${payment.number} · ${payment.methodName}'
                      '${payment.reference == null ? '' : ' · ${payment.reference}'}',
                    ),
                    subtitle: Text(formatDocumentDate(payment.paymentDate)),
                    trailing: Text(
                      '${payment.kind == PaymentKind.refund ? '-' : ''}'
                      '${formatter.format(payment.amount)}',
                    ),
                  ),
              ],
            ),
          if (summary.overrides.isNotEmpty)
            ExpansionTile(
              key: const Key('credit_overrides'),
              tilePadding: EdgeInsets.zero,
              title: Text('Limit overrides (${summary.overrides.length})'),
              children: [
                for (final o in summary.overrides)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(o.reason),
                    subtitle: Text(formatDocumentDate(o.createdAt)),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}
