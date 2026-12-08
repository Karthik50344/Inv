import 'package:equatable/equatable.dart';
import 'package:inventrix/features/sales/domain/entities/sales_invoice.dart';
import 'package:inventrix/shared/domain/value_objects/money.dart';

/// One row of the tax summary: a tax component at one rate, added up over
/// every line of the invoice.
final class TaxSummaryRow extends Equatable {
  /// Creates a row.
  const TaxSummaryRow({
    required this.name,
    required this.type,
    required this.method,
    required this.taxableMinor,
    required this.amountMinor,
    this.rateBasisPoints,
  });

  /// Component name as stored with the invoice (CGST, SGST, IGST, VAT...).
  final String name;

  /// Component type code.
  final String type;

  /// Calculation method code (`percentage` or `fixed`).
  final String method;

  /// Rate in basis points; `null` for a fixed amount.
  final int? rateBasisPoints;

  /// Value the tax was charged on, added up over the lines.
  final int taxableMinor;

  /// Tax charged, added up over the lines.
  final int amountMinor;

  @override
  List<Object?> get props => [
    name,
    type,
    method,
    rateBasisPoints,
    taxableMinor,
    amountMinor,
  ];
}

/// Value of lines that carry no tax for a stated reason (exempt,
/// zero-rated, out of scope).
final class TaxFreeTotal extends Equatable {
  /// Creates a total.
  const TaxFreeTotal({
    required this.treatment,
    required this.label,
    required this.valueMinor,
    required this.lineCount,
  });

  /// Treatment code (`exempt`, `zero_rated`, `out_of_scope`).
  final String treatment;

  /// Display label.
  final String label;

  /// Net value of those lines.
  final int valueMinor;

  /// Number of lines.
  final int lineCount;

  @override
  List<Object?> get props => [treatment, label, valueMinor, lineCount];
}

/// The component-wise tax summary of a sales invoice.
///
/// It is built **only from the data stored with the invoice**: the immutable
/// `LineTaxSnapshot` of each line and the stored line amounts. Nothing is
/// calculated again from today's tax configuration, so a posted invoice
/// prints the tax it was posted with, whatever the settings say now. All
/// arithmetic is in integer minor units.
///
/// `componentTotal + untrackedTax == totalTax` always holds, where
/// `totalTax` is the tax stored on the invoice, so the summary reconciles
/// exactly with the invoice total:
/// * Lines with a snapshot are summed by component and rate (CGST 9 % and
///   CGST 2.5 % are different rows; an invoice with only IGST has no CGST /
///   SGST row).
/// * **Reverse-charge** tax is shown on its own and is not part of the tax
///   the customer pays.
/// * Old invoices (no snapshot) and any rounding difference between a line's
///   stored tax and its components go to [untrackedTaxMinor], so they still
///   show their stored tax.
final class InvoiceTaxSummary extends Equatable {
  /// Creates a summary.
  const InvoiceTaxSummary({
    required this.components,
    required this.taxFree,
    required this.reverseChargeMinor,
    required this.untrackedTaxMinor,
    required this.totalTax,
    required this.taxableMinor,
    required this.effectiveRateBasisPoints,
  });

  /// Builds the summary of [invoice].
  factory InvoiceTaxSummary.fromInvoice(SalesInvoice invoice) {
    final rows = <String, _Acc>{};
    final free = <String, _Free>{};
    var reverseCharge = 0;
    var untracked = 0;
    var taxable = 0;
    final rates = <int>{};
    for (final line in invoice.lines) {
      final lineTax = line.tax.minorUnits;
      if (lineTax > 0) {
        rates.add(line.taxRateBp);
        taxable += line.net.minorUnits;
      }
      final snapshot = line.taxSnapshot;
      if (snapshot == null) {
        untracked += lineTax;
        continue;
      }
      final treatment = snapshot.treatment;
      if (treatment == 'exempt' ||
          treatment == 'zero_rated' ||
          treatment == 'out_of_scope') {
        final f = free.putIfAbsent(treatment, _Free.new);
        f.value += line.net.minorUnits;
        f.lines++;
      }
      if (snapshot.reverseChargeTaxMinor > 0) {
        // Paid by the buyer to the authority: not part of the invoice tax.
        reverseCharge += snapshot.reverseChargeTaxMinor;
        untracked += lineTax;
        continue;
      }
      var sum = 0;
      for (final c in snapshot.components) {
        final key = '${c.type}|${c.name}|${c.rateBasisPoints}|${c.method}';
        final acc = rows.putIfAbsent(
          key,
          () => _Acc(c.name, c.type, c.method, c.rateBasisPoints),
        );
        acc.taxable += c.taxableMinor;
        acc.amount += c.amountMinor;
        sum += c.amountMinor;
      }
      // keeps the summary equal to the stored line tax
      untracked += lineTax - sum;
    }
    final stored = invoice.totals.tax.minorUnits;
    final componentTotal = rows.values.fold<int>(0, (a, r) => a + r.amount);
    // Any remaining difference to the stored invoice tax is shown as is.
    untracked += stored - (componentTotal + untracked);
    return InvoiceTaxSummary(
      components: [
        for (final r in rows.values)
          TaxSummaryRow(
            name: r.name,
            type: r.type,
            method: r.method,
            rateBasisPoints: r.rate,
            taxableMinor: r.taxable,
            amountMinor: r.amount,
          ),
      ],
      taxFree: [
        for (final e in free.entries)
          TaxFreeTotal(
            treatment: e.key,
            label: switch (e.key) {
              'exempt' => 'Exempt supplies',
              'zero_rated' => 'Zero-rated supplies',
              _ => 'Not subject to tax',
            },
            valueMinor: e.value.value,
            lineCount: e.value.lines,
          ),
      ],
      reverseChargeMinor: reverseCharge,
      untrackedTaxMinor: untracked,
      totalTax: invoice.totals.tax,
      taxableMinor: taxable,
      effectiveRateBasisPoints: rates.length == 1 ? rates.first : null,
    );
  }

  /// Tax by component and rate.
  final List<TaxSummaryRow> components;

  /// Exempt, zero-rated and non-taxable value.
  final List<TaxFreeTotal> taxFree;

  /// Reverse-charge tax (payable by the buyer, not on the invoice total).
  final int reverseChargeMinor;

  /// Tax stored on the invoice that has no component detail (old invoices,
  /// rounding). Shown as "Tax".
  final int untrackedTaxMinor;

  /// The tax stored on the invoice.
  final Money totalTax;

  /// Net value of the lines that carry tax.
  final int taxableMinor;

  /// The single combined rate when every taxed line has the same one.
  final int? effectiveRateBasisPoints;

  /// Sum of the component amounts.
  int get componentTotalMinor =>
      components.fold<int>(0, (a, r) => a + r.amountMinor);

  /// Whether any component detail exists.
  bool get hasComponents => components.isNotEmpty;

  /// Whether the rows add up exactly to [totalTax].
  bool get reconciles =>
      componentTotalMinor + untrackedTaxMinor == totalTax.minorUnits;

  @override
  List<Object?> get props => [
    components,
    taxFree,
    reverseChargeMinor,
    untrackedTaxMinor,
    totalTax,
    taxableMinor,
    effectiveRateBasisPoints,
  ];
}

class _Acc {
  _Acc(this.name, this.type, this.method, this.rate);

  final String name;
  final String type;
  final String method;
  final int? rate;
  int taxable = 0;
  int amount = 0;
}

class _Free {
  int value = 0;
  int lines = 0;
}
