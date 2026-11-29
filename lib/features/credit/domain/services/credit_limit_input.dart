import 'package:inventrix/core/errors/failure.dart';
import 'package:inventrix/shared/domain/value_objects/currency_config.dart';
import 'package:inventrix/shared/domain/value_objects/money.dart';

/// Reads and validates a typed credit limit (own or default), the same way
/// for both.
abstract final class CreditLimitInput {
  /// Largest limit accepted, in the main unit of the currency (keeps minor
  /// units far inside a 64-bit integer).
  static const int maxLimitMajorUnits = 1000000000000;

  /// The limit of [text]; `null` for blank text. Zero is valid and means
  /// "no credit". Throws a [FailureException] with a [ValidationFailure]
  /// when the text is not a valid limit.
  static Money? parse(CurrencyConfig currency, String? text) {
    final trimmed = text?.trim() ?? '';
    if (trimmed.isEmpty) {
      return null;
    }
    final limit = currency.parse(trimmed);
    if (limit == null) {
      throw const FailureException(
        ValidationFailure('Enter the credit limit as a number, like 5000.00.'),
      );
    }
    if (limit.isNegative) {
      throw const FailureException(
        ValidationFailure('The credit limit cannot be negative.'),
      );
    }
    final divisor = BigInt.from(10).pow(currency.decimalPlaces).toInt();
    if (limit.minorUnits ~/ divisor > maxLimitMajorUnits) {
      throw const FailureException(
        ValidationFailure('That credit limit is too large.'),
      );
    }
    return limit;
  }
}
