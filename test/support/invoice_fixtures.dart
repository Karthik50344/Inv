/// Hand-built invoices (lines with stored amounts and tax snapshots) for
/// layout, tax summary and PDF tests.
import 'package:inventrix/features/sales/domain/entities/sales_invoice.dart';
import 'package:inventrix/features/sales/domain/entities/sales_line.dart';
import 'package:inventrix/features/sales/domain/entities/sales_totals.dart';
import 'package:inventrix/features/taxation/domain/entities/line_tax_snapshot.dart';
import 'package:inventrix/shared/domain/enums/document_status.dart';
import 'package:inventrix/shared/domain/value_objects/discount.dart';
import 'package:inventrix/shared/domain/value_objects/line_amounts.dart';
import 'package:inventrix/shared/domain/value_objects/money.dart';
import 'package:inventrix/shared/domain/value_objects/quantity.dart';

Money inr(int minor) =>
    Money.fromMinor(minor, currencyCode: 'INR', decimalPlaces: 2);

String money(Money m) => 'INR ${m.toPlainString()}';
String date(DateTime d) => '${d.year}-${d.month}-${d.day}';

TaxSnapshotComponent comp(
  String name,
  String type,
  int? rateBp,
  int taxable,
  int amount, {
  String method = 'percentage',
}) => TaxSnapshotComponent(
  order: 1,
  ruleId: 'r',
  componentId: name,
  name: name,
  type: type,
  method: method,
  rateBasisPoints: rateBp,
  taxableMinor: taxable,
  amountMinor: amount,
  isCompound: false,
  isRecoverable: false,
);

LineTaxSnapshot snap(
  List<TaxSnapshotComponent> components, {
  String treatment = 'standard_rated',
  int reverseCharge = 0,
}) => LineTaxSnapshot(
  regimeId: 'in',
  taxProfileId: 'p',
  taxCategoryId: 'c',
  treatment: treatment,
  pricingMode: 'exclusive',
  transactionDate: DateTime.utc(2026, 6),
  placeOfSupply: 'IN-TN',
  supplyRelation: 'intra',
  ruleIds: const ['r'],
  reverseChargeTaxMinor: reverseCharge,
  components: components,
);

/// A line whose stored amounts are consistent: tax = sum of the components
/// (or [storedTax] for an old line without a snapshot).
SalesLine line(
  int no,
  int net,
  int rateBp, {
  List<TaxSnapshotComponent>? components,
  LineTaxSnapshot? snapshot,
  int? storedTax,
  bool inclusive = false,
  String? classification,
}) {
  final tax =
      storedTax ?? (components ?? []).fold<int>(0, (a, c) => a + c.amountMinor);
  return SalesLine(
    id: 'l$no',
    lineNo: no,
    productId: 'p$no',
    productName: 'Item $no',
    sku: 'SKU-$no',
    unitSymbol: 'pcs',
    unitDecimalPlaces: 0,
    quantity: Quantity.fromUnits(1),
    unitPrice: inr(inclusive ? net + tax : net),
    priceIncludesTax: inclusive,
    discount: const Discount.none(),
    taxRateBp: rateBp,
    amounts: LineAmounts(
      gross: inr(inclusive ? net + tax : net),
      discount: inr(0),
      net: inr(net),
      tax: inr(tax),
      total: inr(net + tax),
    ),
    taxSnapshot: snapshot ?? (components == null ? null : snap(components)),
  );
}

SalesInvoice invoice(
  List<SalesLine> lines, {
  DocumentStatus status = DocumentStatus.posted,
}) => SalesInvoice(
  id: 'inv',
  number: 'INV-000001',
  customerName: 'Acme Traders',
  status: status,
  invoiceDate: DateTime.utc(2026, 6, 1),
  lines: lines,
  totals: SalesTotals.fromLines(lines, zero: inr(0)),
  createdAt: DateTime.utc(2026, 6, 1),
  updatedAt: DateTime.utc(2026, 6, 1),
);
