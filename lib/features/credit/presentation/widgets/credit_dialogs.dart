import 'package:inventrix/core/errors/failure.dart';
import 'package:inventrix/core/formatters/money_formatter.dart';
import 'package:inventrix/features/credit/domain/entities/credit_override.dart';
import 'package:inventrix/shared/domain/value_objects/money.dart';
import 'package:material_ui/material_ui.dart';

/// Asks for a credit limit. Resolves to `null` if cancelled, `''` to remove
/// the limit, otherwise the typed amount.
Future<String?> showCreditLimitDialog(
  BuildContext context, {
  required String title,
  required String explanation,
  String initial = '',
}) => showDialog<String>(
  context: context,
  builder: (_) =>
      _LimitDialog(title: title, explanation: explanation, initial: initial),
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
    required this.initial,
  });

  final String title;
  final String explanation;
  final String initial;

  @override
  State<_LimitDialog> createState() => _LimitDialogState();
}

class _LimitDialogState extends State<_LimitDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initial,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(widget.explanation),
          const SizedBox(height: 12),
          TextField(
            key: const Key('credit_limit_field'),
            controller: _controller,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(
              labelText: 'Credit limit (leave empty for no limit)',
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const Key('credit_limit_save'),
          onPressed: () => Navigator.of(context).pop(_controller.text.trim()),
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
