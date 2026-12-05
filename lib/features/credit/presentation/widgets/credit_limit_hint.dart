import 'package:inventrix/core/formatters/money_formatter.dart';
import 'package:inventrix/core/result/result.dart';
import 'package:inventrix/features/credit/domain/entities/credit_check.dart';
import 'package:inventrix/shared/domain/value_objects/money.dart';
import 'package:material_ui/material_ui.dart';

/// Shows, while a customer is chosen on the sales form, what the customer
/// already owes, the credit limit and what is still available, and what the
/// position would be if this whole sale were on credit. It is information:
/// the limit is applied when the sale is posted, where the user can pay part
/// of it now. The figures come from `CreditEnforcer.preview`.
class CreditLimitHint extends StatefulWidget {
  /// Creates the hint.
  const CreditLimitHint({
    required this.customerId,
    required this.total,
    required this.preview,
    super.key,
  });

  /// The chosen customer.
  final String customerId;

  /// The sale total so far.
  final Money total;

  /// Evaluates a sale that leaves [unpaid] outstanding.
  final Future<Result<CreditCheck>> Function(String customerId, Money unpaid)
  preview;

  @override
  State<CreditLimitHint> createState() => _CreditLimitHintState();
}

class _CreditLimitHintState extends State<CreditLimitHint> {
  late Future<Result<CreditCheck>> _future = _load();

  Future<Result<CreditCheck>> _load() =>
      widget.preview(widget.customerId, widget.total);

  @override
  void didUpdateWidget(CreditLimitHint old) {
    super.didUpdateWidget(old);
    if (old.customerId != widget.customerId || old.total != widget.total) {
      _future = _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    const formatter = MoneyFormatter();
    return FutureBuilder<Result<CreditCheck>>(
      future: _future,
      builder: (context, snapshot) {
        final check = snapshot.data?.valueOrNull;
        if (check == null) {
          return const SizedBox.shrink();
        }
        final limit = check.limit;
        final error = Theme.of(context).colorScheme.error;
        final lines = <String>[
          'Outstanding now: ${formatter.format(check.balance)}',
          if (limit != null) ...[
            'Credit limit: ${formatter.format(limit)}',
            'Available credit: ${formatter.format(check.available!)}',
            if (widget.total.isPositive)
              'If this sale is all on credit: '
                  '${formatter.format(check.projected)}',
          ] else
            'No credit limit.',
        ];
        final exceeded = check.status == CreditStatus.exceeded;
        return Padding(
          key: const Key('sales_credit_hint'),
          padding: const EdgeInsets.only(bottom: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final line in lines) Text(line),
              if (exceeded)
                Text(
                  'Selling all of it on credit would go over the limit by '
                  '${formatter.format(check.overBy)}. Take part of the '
                  'payment now, or approve it when posting.',
                  style: TextStyle(color: error),
                ),
            ],
          ),
        );
      },
    );
  }
}
