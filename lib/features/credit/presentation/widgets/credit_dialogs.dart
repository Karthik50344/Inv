import 'package:inventrix/core/errors/failure.dart';
import 'package:inventrix/core/formatters/money_formatter.dart';
import 'package:inventrix/features/credit/domain/entities/credit_override.dart';
import 'package:inventrix/features/credit/presentation/bloc/party_credit_cubit.dart';
import 'package:inventrix/shared/domain/value_objects/money.dart';
import 'package:material_ui/material_ui.dart';

/// What the user chose in the credit limit dialog.
final class CreditLimitChoice {
  /// Creates a choice.
  const CreditLimitChoice(this.mode, [this.amount = '']);

  /// How the party gets its limit.
  final CreditLimitMode mode;

  /// The typed amount (only for [CreditLimitMode.custom]).
  final String amount;
}

/// Asks how a party gets its credit limit: the default, an amount of its
/// own, or unlimited. Resolves to `null` if cancelled.
///
/// [defaultLabel] is the current default limit as text (or `null` when
/// there is none) so the user sees what "use the default" means.
Future<CreditLimitChoice?> showCreditLimitDialog(
  BuildContext context, {
  required String title,
  required String explanation,
  required CreditLimitMode initialMode,
  String? defaultLabel,
  String initial = '',
}) => showDialog<CreditLimitChoice>(
  context: context,
  builder: (_) => _LimitDialog(
    title: title,
    explanation: explanation,
    initialMode: initialMode,
    defaultLabel: defaultLabel,
    initial: initial,
  ),
);

/// Explains that a document would exceed the credit limit and asks for the
/// reason to override it. Resolves to the request, or `null` if cancelled.
Future<CreditOverrideRequest?> showCreditOverrideDialog(
  BuildContext context,
  CreditLimitExceededFailure failure,
) => showDialog<CreditOverrideRequest>(
  context: context,
  builder: (_) => _OverrideDialog(failure: failure),
);

class _LimitDialog extends StatefulWidget {
  const _LimitDialog({
    required this.title,
    required this.explanation,
    required this.initialMode,
    required this.defaultLabel,
    required this.initial,
  });

  final String title;
  final String explanation;
  final CreditLimitMode initialMode;
  final String? defaultLabel;
  final String initial;

  @override
  State<_LimitDialog> createState() => _LimitDialogState();
}

class _LimitDialogState extends State<_LimitDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initial,
  );
  late CreditLimitMode _mode = widget.initialMode;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final defaultText = widget.defaultLabel == null
        ? 'There is no default limit, so there is no limit.'
        : 'The default limit is ${widget.defaultLabel}.';
    return AlertDialog(
      title: Text(widget.title),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(widget.explanation),
            const SizedBox(height: 12),
            SegmentedButton<CreditLimitMode>(
              key: const Key('credit_limit_mode'),
              segments: const [
                ButtonSegment(
                  value: CreditLimitMode.useDefault,
                  label: Text('Default'),
                ),
                ButtonSegment(
                  value: CreditLimitMode.custom,
                  label: Text('Custom'),
                ),
                ButtonSegment(
                  value: CreditLimitMode.unlimited,
                  label: Text('Unlimited'),
                ),
              ],
              selected: {_mode},
              onSelectionChanged: (selection) =>
                  setState(() => _mode = selection.first),
            ),
            const SizedBox(height: 12),
            if (_mode == CreditLimitMode.custom)
              TextField(
                key: const Key('credit_limit_field'),
                controller: _controller,
                autofocus: true,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(labelText: 'Credit limit'),
              )
            else if (_mode == CreditLimitMode.useDefault)
              Text(defaultText, key: const Key('credit_limit_default_info'))
            else
              const Text(
                'No limit will be applied, even if a default limit is set.',
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const Key('credit_limit_save'),
          onPressed: () => Navigator.of(context).pop(
            CreditLimitChoice(
              _mode,
              _mode == CreditLimitMode.custom ? _controller.text.trim() : '',
            ),
          ),
          child: const Text('Save'),
        ),
      ],
    );
  }
}

class _OverrideDialog extends StatefulWidget {
  const _OverrideDialog({required this.failure});

  final CreditLimitExceededFailure failure;

  @override
  State<_OverrideDialog> createState() => _OverrideDialogState();
}

class _OverrideDialogState extends State<_OverrideDialog> {
  final _controller = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final request = CreditOverrideRequest(reason: _controller.text);
    if (!request.isValid) {
      setState(
        () => _error =
            'Give a reason of ${CreditOverrideRequest.minReasonLength}-'
            '${CreditOverrideRequest.maxReasonLength} characters.',
      );
      return;
    }
    Navigator.of(context).pop(request);
  }

  @override
  Widget build(BuildContext context) {
    Money money(int minor) => Money.fromMinor(
      minor,
      currencyCode: widget.failure.currencyCode,
      decimalPlaces: widget.failure.decimalPlaces,
    );
    const formatter = MoneyFormatter();
    final f = widget.failure;
    return AlertDialog(
      title: const Text('Credit limit exceeded'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(f.userMessage),
            const SizedBox(height: 8),
            Text('Limit: ${formatter.format(money(f.limitMinor))}'),
            Text('Current balance: ${formatter.format(money(f.balanceMinor))}'),
            Text('This document: ${formatter.format(money(f.increaseMinor))}'),
            const SizedBox(height: 12),
            const Text(
              'Going over the limit is recorded in the audit trail with your '
              'reason. This app has no sign-in, so only continue if you are '
              'allowed to approve it.',
            ),
            const SizedBox(height: 8),
            TextField(
              key: const Key('credit_override_reason'),
              controller: _controller,
              autofocus: true,
              maxLength: CreditOverrideRequest.maxReasonLength,
              decoration: InputDecoration(
                labelText: 'Reason for the override',
                errorText: _error,
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const Key('credit_override_confirm'),
          onPressed: _submit,
          child: const Text('Override and post'),
        ),
      ],
    );
  }
}
