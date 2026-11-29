import 'package:inventrix/core/utils/decimal_text.dart';

/// A monetary cell of an export table: the exact stored integer in minor
/// units together with the decimal places of its currency.
///
/// It is turned into text only when a file is written, by integer
/// arithmetic on the text (no floating point, no division), so
/// `130000` with 2 decimal places is `1300.00`, `1300` with 0 decimal
/// places is `1300` and `1300000` with 3 decimal places is `1300.000`.
/// Every writer (CSV, Excel, PDF) uses this one conversion, so the same
/// amount can never be written two different ways.
final class ExportMoney {
  /// Creates an amount of [minorUnits] with [decimalPlaces] fraction digits.
  const ExportMoney(this.minorUnits, this.decimalPlaces);

  /// The stored integer (negative for refunds and credits).
  final int minorUnits;

  /// Fraction digits of the currency (0 to 4).
  final int decimalPlaces;

  /// Plain decimal text without a currency symbol or grouping, for example
  /// `1300.00` or `-0.75`.
  @override
  String toString() => formatScaledDecimal(minorUnits, scale: decimalPlaces);

  @override
  bool operator ==(Object other) =>
      other is ExportMoney &&
      other.minorUnits == minorUnits &&
      other.decimalPlaces == decimalPlaces;

  @override
  int get hashCode => Object.hash(minorUnits, decimalPlaces);
}
