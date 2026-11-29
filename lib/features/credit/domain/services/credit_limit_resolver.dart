import 'package:inventrix/core/result/result.dart';
import 'package:inventrix/features/credit/domain/entities/effective_credit_limit.dart';
import 'package:inventrix/features/credit/domain/repositories/credit_defaults_repository.dart';
import 'package:inventrix/features/credit/domain/repositories/credit_repository.dart';
import 'package:inventrix/features/payments/domain/entities/party_type.dart';

/// Decides which credit limit applies to one customer or supplier. This is
/// the single place that knows the order, used by the posting guard and by
/// every screen, so they can never disagree:
///
/// 1. the party's own limit, if it has one;
/// 2. otherwise unlimited, if the party was explicitly set to unlimited;
/// 3. otherwise the default limit of its kind, if one is configured;
/// 4. otherwise no limit.
///
/// A customer and a supplier never share a default.
final class CreditLimitResolver {
  /// Creates the resolver.
  const CreditLimitResolver({
    required CreditRepository credits,
    required CreditDefaultsRepository defaults,
  }) : _credits = credits,
       _defaults = defaults;

  final CreditRepository _credits;
  final CreditDefaultsRepository _defaults;

  /// The limit that applies to [partyId].
  Future<Result<EffectiveCreditLimit>> resolve(
    PartyType type,
    String partyId,
  ) async {
    final own = await _credits.limitOf(type, partyId);
    if (own.isFailure) {
      return Result.failure(own.failureOrNull!);
    }
    if (own.valueOrNull != null) {
      return Result.success(
        EffectiveCreditLimit(
          limit: own.valueOrNull,
          source: CreditLimitSource.own,
        ),
      );
    }
    final unlimited = await _credits.isUnlimited(type, partyId);
    if (unlimited.isFailure) {
      return Result.failure(unlimited.failureOrNull!);
    }
    if (unlimited.valueOrNull ?? false) {
      return const Result.success(
        EffectiveCreditLimit(limit: null, source: CreditLimitSource.unlimited),
      );
    }
    final fallback = await _defaults.defaultLimit(type);
    if (fallback.isFailure) {
      return Result.failure(fallback.failureOrNull!);
    }
    final value = fallback.valueOrNull;
    return Result.success(
      EffectiveCreditLimit(
        limit: value,
        source: value == null
            ? CreditLimitSource.none
            : CreditLimitSource.defaultLimit,
      ),
    );
  }
}
