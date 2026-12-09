import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:inventrix/core/formatters/money_formatter.dart';
import 'package:inventrix/features/credit/domain/entities/credit_check.dart';
import 'package:inventrix/features/credit/domain/entities/credit_override.dart';
import 'package:inventrix/features/credit/presentation/bloc/posting_terms_cubit.dart';
import 'package:inventrix/features/payments/domain/entities/party_type.dart';
import 'package:inventrix/features/payments/domain/entities/payment_method.dart';
import 'package:inventrix/features/payments/domain/entities/payment_plan.dart';
import 'package:inventrix/shared/domain/value_objects/money.dart';
import 'package:material_ui/material_ui.dart';

/// What the user decided in the "how is it paid" dialog.
final class PostingTermsResult {
  /// Creates a result.
  const PostingTermsResult({required this.plan, this.override});

  /// The payments taken now (empty: everything on credit / payable).
  final PaymentPlan plan;

  /// The approval to go over the credit limit, when one was needed.
  final CreditOverrideRequest? override;
}

/// Asks how a sale (or purchase) is paid before it is posted: any amounts
/// with any payment methods (**Pay now**), the rest stays **Pay later
/// (credit)**. Shows the credit limit, what is owed and what would be owed
/// afterwards, live; an over-limit document needs a reason.
///
/// [cubit] is closed with the dialog. Resolves to `null` when cancelled.
Future<PostingTermsResult?> showPostingTermsDialog(
  BuildContext context, {
  required PostingTermsCubit cubit,
  required PartyType partyType,
  required List<PaymentMethod> methods,
  required String title,
}) {
  cubit.start();
  return showDialog<PostingTermsResult>(
    context: context,
    builder: (_) => BlocProvider.value(
      value: cubit,
      child: _TermsDialog(
        partyType: partyType,
        methods: methods,
        title: title,
      ),
    ),
  ).whenComplete(cubit.close);
}

class _TermsDialog extends StatefulWidget {
  const _TermsDialog({
    required this.partyType,
    required this.methods,
    required this.title,
  });

  final PartyType partyType;
  final List<PaymentMethod> methods;
  final String title;

  @override
  State<_TermsDialog> createState() => _TermsDialogState();
}

class _TermsDialogState extends State<_TermsDialog> {
  final Map<String, TextEditingController> _controllers = {};
  final TextEditingController _reason = TextEditingController();

  TextEditingController _controllerOf(String id) =>
      _controllers.putIfAbsent(id, TextEditingController.new);

  @override
  void dispose() {
    for (final controller in _controllers.values) {
      controller.dispose();
    }
    _reason.dispose();
    super.dispose();
  }

  void _full(PostingTermsCubit cubit, String id) {
    for (final entry in _controllers.entries) {
      entry.value.text = '';
    }
    _controllerOf(id).text = cubit.state.total.toPlainString();
    cubit.payFull(id);
  }

  @override
  Widget build(BuildContext context) {
    const formatter = MoneyFormatter();
    final isCustomer = widget.partyType == PartyType.customer;
    final cubit = context.read<PostingTermsCubit>();
    return BlocBuilder<PostingTermsCubit, PostingTermsState>(
      builder: (context, state) {
        final error = Theme.of(context).colorScheme.error;
        Widget row(String label, String value, {Key? key, bool bold = false}) =>
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Flexible(child: Text(label)),
                  Text(
                    value,
                    key: key,
                    style: bold
                        ? const TextStyle(fontWeight: FontWeight.bold)
                        : null,
                  ),
                ],
              ),
            );
        final check = state.check;
        final credit = state.credit;
        return AlertDialog(
          title: Text(widget.title),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                row(
                  'Total',
                  formatter.format(state.total),
                  key: const Key('terms_total'),
                  bold: true,
                ),
                const SizedBox(height: 12),
                Text(
                  isCustomer ? 'Pay now' : 'Pay now (to the supplier)',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                for (final method in widget.methods)
                  Padding(
                    padding: const EdgeInsets.all(6),
                    child: Row(
                      children: [
                        Expanded(
                          child: TextField(
                            key: Key('terms_amount_${method.id}'),
                            controller: _controllerOf(method.id),
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            decoration: InputDecoration(
                              labelText: '${method.name} - Amount Paid',
                            ),
                            onChanged: (text) => cubit.setAmount(method.id, text),
                          ),
                        ),
                        TextButton(
                          key: Key('terms_full_${method.id}'),
                          onPressed: () => _full(cubit, method.id),
                          child: const Text('Full'),
                        ),
                      ],
                    ),
                  ),
                const SizedBox(height: 8),
                row(
                  'Amount Paid',
                  formatter.format(state.paid),
                  key: const Key('terms_paid'),
                ),
                row(
                  isCustomer
                      ? 'Pay Later (Credit) - Credit Amount'
                      : 'Pay later - left to pay',
                  credit == null ? '-' : formatter.format(credit),
                  key: const Key('terms_credit'),
                  bold: true,
                ),
                if (state.unpaidNotAllowed)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      'This sale must be paid in full at the counter.',
                      key: const Key('terms_must_pay'),
                      style: TextStyle(color: error),
                    ),
                  ),
                if (state.problem != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      state.problem!,
                      key: const Key('terms_problem'),
                      style: TextStyle(color: error),
                    ),
                  ),
                if (state.checkError != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      state.checkError!,
                      key: const Key('terms_check_error'),
                      style: TextStyle(color: error),
                    ),
                  ),
                if (check != null) ...[
                  const Divider(height: 24),
                  _creditSummary(context, check, formatter, row, isCustomer),
                ],
                if (state.needsOverride) ...[
                  const SizedBox(height: 8),
                  Text(
                    'This goes over the limit. Only continue if you are '
                    'allowed to approve it: your reason is kept in the '
                    'audit trail. This app has no sign-in.',
                    style: TextStyle(color: error),
                  ),
                  TextField(
                    key: const Key('credit_override_reason'),
                    controller: _reason,
                    maxLength: CreditOverrideRequest.maxReasonLength,
                    decoration: const InputDecoration(
                      labelText: 'Reason for the approval',
                    ),
                    onChanged: cubit.setReason,
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton(
              key: const Key('terms_confirm'),
              onPressed: state.canConfirm
                  ? () => Navigator.of(context).pop(
                      PostingTermsResult(
                        plan: state.plan,
                        override: state.needsOverride
                            ? state.overrideRequest
                            : null,
                      ),
                    )
                  : null,
              child: Text(
                state.needsOverride ? 'Approve and post' : 'Post',
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _creditSummary(
    BuildContext context,
    CreditCheck check,
    MoneyFormatter formatter,
    Widget Function(String, String, {Key? key, bool bold}) row,
    bool isCustomer,
  ) {
    final limit = check.limit;
    if (limit == null) {
      return Text(
        isCustomer
            ? '${check.partyName} has no credit limit.'
            : 'There is no limit on what we owe ${check.partyName}.',
        key: const Key('terms_no_limit'),
      );
    }
    final Money available = check.available!;
    final exceeded = check.status == CreditStatus.exceeded;
    final String status = switch (check.status) {
      CreditStatus.exceeded =>
        'Over the limit by ${formatter.format(check.overBy)}. Approval needed.',
      CreditStatus.warning => 'Within the limit, but close to it.',
      _ => 'Within the limit.',
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          check.partyName,
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        row(
          isCustomer ? 'Credit Limit' : 'Payable limit',
          formatter.format(limit),
        ),
        row(
          isCustomer ? 'Outstanding now' : 'We owe now',
          formatter.format(check.balance),
        ),
        row(
          isCustomer ? 'Available Credit' : 'Room left under the limit',
          formatter.format(available),
        ),
        row(
          isCustomer ? 'New credit requested' : 'New amount owed',
          formatter.format(check.increase),
        ),
        row(
          isCustomer ? 'Outstanding after this sale' : 'We would owe after',
          formatter.format(check.projected),
          key: const Key('terms_projected'),
          bold: true,
        ),
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
            status,
            key: const Key('terms_status'),
            style: exceeded
                ? TextStyle(color: Theme.of(context).colorScheme.error)
                : null,
          ),
        ),
      ],
    );
  }
}
