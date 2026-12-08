import 'package:inventrix/core/formatters/money_formatter.dart';
import 'package:inventrix/shared/domain/value_objects/money.dart';

/// Money as shown on the POS screens (with the currency symbol).
String posMoney(Money money) => const MoneyFormatter().format(money);

/// A tax rate in basis points as `9`, `2.5` or `18`.
String posRate(int basisPoints) {
  final whole = basisPoints ~/ 100;
  final fraction = basisPoints % 100;
  if (fraction == 0) {
    return '$whole';
  }
  final digits = fraction
      .toString()
      .padLeft(2, '0')
      .replaceFirst(RegExp(r'0$'), '');
  return '$whole.$digits';
}
