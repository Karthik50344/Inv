import 'package:inventrix/app/theme/app_spacing.dart';
import 'package:inventrix/features/pos/presentation/widgets/pos_format.dart';
import 'package:inventrix/features/sales/domain/entities/sales_totals.dart';
import 'package:inventrix/features/sales/domain/services/invoice_tax_summary.dart';
import 'package:inventrix/shared/domain/value_objects/money.dart';
import 'package:inventrix/shared/presentation/widgets/app_widgets.dart';
import 'package:material_ui/material_ui.dart';

/// Subtotal, discount, taxable amount, tax by component and the grand total.
///
/// Everything comes from the existing sales totals and tax summary; nothing
/// is calculated here. With [receivedLine] and [changeLine] it also shows
/// what was handed over and the change or balance, so the totals stay on
/// screen during checkout.
class PosTotalsCard extends StatelessWidget {
  /// Creates the card.
  const PosTotalsCard({
    required this.totals,
    required this.taxSummary,
    this.received,
    this.change,
    this.balance,
    this.compact = false,
    super.key,
  });

  /// Totals of the cart.
  final SalesTotals totals;

  /// Tax by component.
  final InvoiceTaxSummary? taxSummary;

  /// Amount received so far.
  final Money? received;

  /// Change due.
  final Money? change;

  /// Left unpaid.
  final Money? balance;

  /// Whether the detail rows are hidden behind the total.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final rows = <Widget>[
      if (!compact) ...[
        _Row('Subtotal', posMoney(totals.gross)),
        if (totals.discount.isPositive)
          _Row('Discount', '− ${posMoney(totals.discount)}'),
        _Row('Taxable amount', posMoney(totals.net)),
        for (final row in taxSummary?.components ?? const <TaxSummaryRow>[])
          _Row(
            row.rateBasisPoints == null
                ? row.name
                : '${row.name} ${posRate(row.rateBasisPoints!)}%',
            posMoney(
              Money.fromMinor(
                row.amountMinor,
                currencyCode: totals.tax.currencyCode,
                decimalPlaces: totals.tax.decimalPlaces,
              ),
            ),
            subtle: true,
          ),
        if ((taxSummary?.untrackedTaxMinor ?? 0) != 0)
          _Row(
            'Tax',
            posMoney(
              Money.fromMinor(
                taxSummary!.untrackedTaxMinor,
                currencyCode: totals.tax.currencyCode,
                decimalPlaces: totals.tax.decimalPlaces,
              ),
            ),
            subtle: true,
          ),
        _Row('Total tax', posMoney(totals.tax)),
        const Divider(height: AppSpacing.s16),
      ],
      Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text('Grand total', style: theme.textTheme.titleMedium),
          Text(
            posMoney(totals.total),
            key: const Key('pos_grand_total'),
            style: theme.textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
      if (received != null) ...[
        AppSpacing.gap8,
        _Row('Amount received', posMoney(received!)),
      ],
      if (change != null && change!.isPositive)
        _Row('Change due', posMoney(change!), strong: true),
      if (balance != null && balance!.isPositive)
        _Row('Balance due (pay later)', posMoney(balance!), strong: true),
    ];
    return AppCard(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.s16,
        vertical: AppSpacing.s12,
      ),
      child: Column(children: rows),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row(
    this.label,
    this.value, {
    this.subtle = false,
    this.strong = false,
  });

  final String label;
  final String value;
  final bool subtle;
  final bool strong;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = strong
        ? theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)
        : theme.textTheme.bodyMedium?.copyWith(
            color: subtle ? theme.colorScheme.onSurfaceVariant : null,
          );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Padding(
            padding: EdgeInsets.only(left: subtle ? AppSpacing.s12 : 0),
            child: Text(label, style: style),
          ),
          Text(value, style: style),
        ],
      ),
    );
  }
}
