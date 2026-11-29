import 'package:inventrix/core/result/result.dart';
import 'package:inventrix/features/payments/domain/entities/party_type.dart';
import 'package:inventrix/shared/domain/value_objects/money.dart';

/// The default credit limit of customers and of suppliers (one of each).
///
/// A customer or supplier without a limit of its own follows the default of
/// its kind. `null` means no default (no limit).
abstract interface class CreditDefaultsRepository {
  /// The default limit for [type]; `null` when none is set.
  ///
  /// A default stored in another currency than the current one fails (it is
  /// never read as "no limit"), so a currency change cannot silently remove
  /// it.
  Future<Result<Money?>> defaultLimit(PartyType type);

  /// Sets or clears (`null`) the default limit for [type].
  Future<Result<void>> setDefaultLimit(PartyType type, Money? limit);
}
