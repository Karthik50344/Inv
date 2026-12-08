import 'package:inventrix/app/theme/app_spacing.dart';
import 'package:inventrix/app/theme/app_theme_extensions.dart';
import 'package:inventrix/core/formatters/money_formatter.dart';
import 'package:inventrix/features/sales/domain/entities/sales_invoice.dart';
import 'package:inventrix/features/sales/domain/services/invoice_layout.dart';
import 'package:inventrix/features/sales/domain/services/invoice_tax_summary.dart';
import 'package:inventrix/shared/domain/value_objects/money.dart';
import 'package:inventrix/shared/presentation/widgets/app_card.dart';
import 'package:material_ui/material_ui.dart';

/// The component-wise tax summary of a posted or draft invoice (CGST + SGST,
/// IGST, VAT...), from the tax snapshots stored with its lines. Nothing is
/// recalculated. Invoices without snapshots show their stored tax as one
/// line, so old invoices keep opening.
class InvoiceTaxSummaryCard extends StatelessWidget {
  /// Creates the card.
  const InvoiceTaxSummaryCard({required this.invoice, super.key});

  /// The invoice.
  final SalesInvoice invoice;

  @override
  Widget build(BuildContext context) {
    final summary = InvoiceTaxSummary.fromInvoice(invoice);
    if (!summary.hasComponents &&
        summary.untrackedTaxMinor == 0 &&
        summary.taxFree.isEmpty &&
        summary.reverseChargeMinor == 0) {
      return const SizedBox.shrink();
    }
    const formatter = MoneyFormatter();
    final theme = Theme.of(context);
    final tokens = context.appColors;
    final tax = invoice.totals.tax;
    Money minor(int value) => Money.fromMinor(
      value,
      currencyCode: tax.currencyCode,
      decimalPlaces: tax.decimalPlaces,
    );

    Widget row(
      List<String> cells, {
      bool header = false,
      bool strong = false,
      Key? key,
    }) {
      final style = header
          ? theme.textTheme.labelMedium?.copyWith(color: tokens.textSecondary)
          : (strong
                ? theme.textTheme.titleSmall
                : theme.textTheme.bodyMedium);
      return Padding(
        key: key,
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            Expanded(flex: 4, child: Text(cells[0], style: style)),
            Expanded(
              flex: 2,
              child: Text(cells[1], style: style, textAlign: TextAlign.end),
            ),
            Expanded(
              flex: 3,
              child: Text(cells[2], style: style, textAlign: TextAlign.end),
            ),
            Expanded(
              flex: 3,
              child: Text(cells[3], style: style, textAlign: TextAlign.end),
            ),
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.s8),
      child: AppCard(
        key: const Key('tax_summary'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Tax summary', style: theme.textTheme.titleSmall),
            AppSpacing.gap8,
            row(['Tax', 'Rate', 'Taxable', 'Amount'], header: true),
            Divider(height: 1, color: tokens.divider),
            for (final r in summary.components)
              row(
                [
                  r.name,
                  r.rateBasisPoints == null
                      ? 'Fixed'
                      : InvoiceLayout.percent(r.rateBasisPoints!),
                  formatter.format(minor(r.taxableMinor)),
                  formatter.format(minor(r.amountMinor)),
                ],
                key: Key('tax_row_${r.type}_${r.rateBasisPoints}'),
              ),
            if (summary.untrackedTaxMinor != 0)
              row(
                [
                  'Tax',
                  '',
                  '',
                  formatter.format(minor(summary.untrackedTaxMinor)),
                ],
                key: const Key('tax_row_stored'),
              ),
            Divider(height: 1, color: tokens.divider),
            row(
              [
                'Total tax',
                summary.effectiveRateBasisPoints == null
                    ? ''
                    : InvoiceLayout.percent(summary.effectiveRateBasisPoints!),
                formatter.format(minor(summary.taxableMinor)),
                formatter.format(tax),
              ],
              strong: true,
              key: const Key('tax_row_total'),
            ),
            for (final f in summary.taxFree)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  '${f.label}: ${formatter.format(minor(f.valueMinor))} '
                  '(${f.lineCount} ${f.lineCount == 1 ? 'item' : 'items'})',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: tokens.textSecondary,
                  ),
                ),
              ),
            if (summary.reverseChargeMinor > 0)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  'Reverse charge tax ${formatter.format(minor(summary.reverseChargeMinor))} '
                  'is payable by the buyer and is not part of the total.',
                  key: const Key('tax_reverse_charge'),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: tokens.textSecondary,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
