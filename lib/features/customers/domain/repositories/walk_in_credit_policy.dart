import 'package:inventrix/core/result/result.dart';

/// The business rule that decides whether the walk-in customer may buy on
/// credit.
///
/// By default it may not: a counter sale is paid when it is posted, so no
/// unidentified balance builds up. When the owner explicitly allows it, a
/// sale to the walk-in customer may be left unpaid and the amount shows up
/// as a receivable of the walk-in account.
abstract interface class WalkInCreditPolicy {
  /// Whether sales on credit to the walk-in customer are allowed.
  Future<Result<bool>> isCreditAllowed();

  /// Allows or forbids sales on credit to the walk-in customer.
  Future<Result<void>> setCreditAllowed(bool value);
}
