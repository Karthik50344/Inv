import 'package:inventrix/app/theme/app_spacing.dart';
import 'package:inventrix/app/theme/app_theme_extensions.dart';
import 'package:inventrix/core/formatters/money_formatter.dart';
import 'package:inventrix/features/sales/domain/entities/sales_line.dart';
import 'package:inventrix/shared/presentation/widgets/app_card.dart';
import 'package:material_ui/material_ui.dart';

/// The items of an invoice as one compact list (a single card with divided
/// rows) instead of a card per line, so invoices with 100+ items stay
/// readable and cheap to scroll. Each row shows the item, SKU, code,
/// quantity, price, discount, taxable value, tax and line total.
class InvoiceLinesList extends StatelessWidget {
  /// Creates the list.
  const InvoiceLinesList({required this.lines, super.key});

  /// The invoice lines.
  final List<SalesLine> lines;

  @override
  Widget build(BuildContext context) {
    const formatter = MoneyFormatter();
    final theme = Theme.of(context);
    final tokens = context.appColors;
    return AppCard(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s12),
      child: Column(
        children: [
          for (var i = 0; i < lines.length; i++)
            _row(context, lines[i], i == lines.length - 1, formatter, theme, tokens),
        ],
      ),
    );
  }

  Widget _row(
    BuildContext context,
    SalesLine line,
    bool last,
    MoneyFormatter formatter,
    ThemeData theme, AppColorTokens tokens,
  ) {
    final code = line.classification?.code;
    return Container(
      key: Key('detail_line_${line.lineNo}'),
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.s8),
      decoration: BoxDecoration(
        border: last ? null : Border(bottom: BorderSide(color: tokens.divider)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 26,
            child: Text(
              '${line.lineNo}',
              style: theme.textTheme.bodySmall?.copyWith(
                color: tokens.textSecondary,
              ),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${line.productName} (${line.sku})',
                  style: theme.textTheme.titleSmall,
                ),
                const SizedBox(height: 2),
                Text(
                  [
                    if (code != null) 'HSN/SAC $code',
                    '${line.quantity.toDecimalString()} ${line.unitSymbol} '
                        '× ${formatter.format(line.unitPrice)}'
                        '${line.priceIncludesTax ? ' (incl. tax)' : ''}',
                    if (line.discountAmount.isPositive)
                      'discount ${formatter.format(line.discountAmount)}',
                    'taxable ${formatter.format(line.net)}',
                    if (line.taxRateBp > 0 || line.tax.isPositive)
                      '${line.taxName ?? 'Tax'} ${formatter.format(line.tax)}',
                  ].join(' · '),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: tokens.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          AppSpacing.hGap8,
          Text(
            formatter.format(line.total),
            style: context.appText.financialSmall,
          ),
        ],
      ),
    );
  }
}
