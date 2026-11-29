import 'package:equatable/equatable.dart';
import 'package:inventrix/shared/domain/value_objects/money.dart';

/// Where the credit limit that applies to a customer or supplier comes from.
enum CreditLimitSource {
  /// The party has a limit of its own.
  own,

  /// The party has none of its own, so the default limit of its kind
  /// (customer or supplier) applies.
  defaultLimit,

  /// The party was explicitly set to unlimited, whatever the default is.
  unlimited,

  /// The party has none of its own and no default is configured.
  none,
}

/// The credit limit that applies right now, and where it comes from.
final class EffectiveCreditLimit extends Equatable {
  /// Creates a limit.
  const EffectiveCreditLimit({required this.limit, required this.source});

  /// The limit; `null` means no limit (see [source] for why).
  final Money? limit;

  /// Where [limit] comes from.
  final CreditLimitSource source;

  /// Whether a limit applies.
  bool get isLimited => limit != null;

  @override
  List<Object?> get props => [limit, source];
}
