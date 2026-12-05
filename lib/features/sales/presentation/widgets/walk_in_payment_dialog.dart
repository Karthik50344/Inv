import 'package:inventrix/core/formatters/money_formatter.dart';
import 'package:inventrix/features/payments/domain/entities/payment_method.dart';
import 'package:inventrix/shared/domain/value_objects/money.dart';
import 'package:inventrix/shared/presentation/widgets/app_widgets.dart';
import 'package:material_ui/material_ui.dart';

/// How the walk-in customer paid.
final class WalkInPaymentChoice {
  /// Paid now with the method [methodId].
  const WalkInPaymentChoice.paid(String this.methodId) : split = false;

  /// Not paid: the total stays outstanding on the walk-in account.
  const WalkInPaymentChoice.onCredit() : methodId = null, split = false;

  /// Pay with several methods (and, when allowed, leave a rest on credit).
  const WalkInPaymentChoice.split() : methodId = null, split = true;

  /// The payment method, or `null` for a credit or split sale.
  final String? methodId;

  /// Whether the user wants to split the payment.
  final bool split;
}

/// Asks how the walk-in customer paid before a counter sale is posted.
///
/// Returns `null` when the user cancels. The "on credit" option is only
/// offered when the business allows credit sales to the walk-in customer.
Future<WalkInPaymentChoice?> showWalkInPaymentDialog(
  BuildContext context, {
  required Money total,
  required List<PaymentMethod> methods,
  required bool creditAllowed,
  bool splitAvailable = false,
}) {
  return showDialog<WalkInPaymentChoice>(
    context: context,
    builder: (dialogContext) => _WalkInPaymentDialog(
      total: total,
      methods: methods,
      creditAllowed: creditAllowed,
      splitAvailable: splitAvailable,
    ),
  );
}

class _WalkInPaymentDialog extends StatefulWidget {
  const _WalkInPaymentDialog({
    required this.total,
    required this.methods,
    required this.creditAllowed,
    required this.splitAvailable,
  });

  final Money total;
  final List<PaymentMethod> methods;
  final bool creditAllowed;
  final bool splitAvailable;

  @override
  State<_WalkInPaymentDialog> createState() => _WalkInPaymentDialogState();
}

class _WalkInPaymentDialogState extends State<_WalkInPaymentDialog> {
  static const String _credit = '__credit__';
  late String? _selected = _initial();

  String? _initial() {
    for (final method in widget.methods) {
      if (method.id == 'pm-cash') {
        return method.id;
      }
    }
    return widget.methods.isEmpty ? null : widget.methods.first.id;
  }

  Widget _option({
    required Key key,
    required String value,
    required String title,
    String? subtitle,
  }) {
    final selected = _selected == value;
    return ListTile(
      key: key,
      contentPadding: EdgeInsets.zero,
      title: Text(title),
      subtitle: subtitle == null ? null : Text(subtitle),
      trailing: Icon(
        selected ? Icons.radio_button_checked : Icons.radio_button_off,
      ),
      selected: selected,
      onTap: () => setState(() => _selected = value),
    );
  }

  @override
  Widget build(BuildContext context) {
    const formatter = MoneyFormatter();
    return AlertDialog(
      key: const Key('walk_in_payment_dialog'),
      title: const Text('Post counter sale'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Total ${formatter.format(widget.total)}. Choose how the '
              'walk-in customer paid. The payment is recorded together '
              'with the sale.',
            ),
            const SizedBox(height: 8),
            for (final method in widget.methods)
              _option(
                key: Key('walk_in_method_${method.id}'),
                value: method.id,
                title: method.name,
              ),
            if (widget.creditAllowed)
              _option(
                key: const Key('walk_in_credit_option'),
                value: _credit,
                title: 'On credit (pay later)',
                subtitle:
                    'The amount stays outstanding on the walk-in account.',
              ),
          ],
        ),
      ),
      actions: [
        AppButton(
          label: 'Cancel',
          variant: AppButtonVariant.outlined,
          onPressed: () => Navigator.of(context).pop(),
        ),
        if (widget.splitAvailable)
          AppButton(
            key: const Key('walk_in_split'),
            label: 'Split payment...',
            variant: AppButtonVariant.outlined,
            onPressed: () =>
                Navigator.of(context).pop(const WalkInPaymentChoice.split()),
          ),
        AppButton(
          key: const Key('walk_in_post_confirm'),
          label: 'Post and record payment',
          onPressed: _selected == null
              ? null
              : () => Navigator.of(context).pop(
                  _selected == _credit
                      ? const WalkInPaymentChoice.onCredit()
                      : WalkInPaymentChoice.paid(_selected!),
                ),
        ),
      ],
    );
  }
}
