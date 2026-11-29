import 'package:inventrix/core/errors/failure.dart';
import 'package:inventrix/core/result/result.dart';
import 'package:inventrix/core/services/clock.dart';
import 'package:inventrix/features/customers/domain/entities/customer.dart';
import 'package:inventrix/features/customers/domain/repositories/customer_repository.dart';
import 'package:inventrix/features/settings/domain/repositories/settings_repository.dart';

/// Makes sure the built-in walk-in customer exists and returns it.
///
/// The customer has a fixed id ([Customer.walkInId]), so calling this any
/// number of times (at start-up, from the sales form, after a restore)
/// never creates a second one and never touches the other customers. It is
/// created only when missing; an existing row is returned as it is.
final class EnsureWalkInCustomer {
  /// Creates the use case.
  const EnsureWalkInCustomer({
    required CustomerRepository customers,
    required SettingsRepository settings,
    required Clock clock,
  }) : _customers = customers,
       _settings = settings,
       _clock = clock;

  final CustomerRepository _customers;
  final SettingsRepository _settings;
  final Clock _clock;

  /// Returns the walk-in customer, creating it when it is missing.
  Future<Result<Customer>> call() async {
    final existing = await _customers.getById(Customer.walkInId);
    final found = existing.valueOrNull;
    if (found != null) {
      return Result.success(found);
    }
    final failure = existing.failureOrNull!;
    if (failure is! NotFoundFailure) {
      return Result.failure(failure);
    }
    final currencyResult = await _settings.getCurrencyConfig();
    final currency = currencyResult.valueOrNull;
    if (currency == null) {
      return Result.failure(currencyResult.failureOrNull!);
    }
    final now = _clock.now();
    final customer = Customer(
      id: Customer.walkInId,
      name: Customer.walkInName,
      openingBalance: currency.zero(),
      createdAt: now,
      updatedAt: now,
    );
    final created = await _customers.create(customer);
    if (created.isFailure) {
      // Another caller may have created it in the meantime.
      final again = await _customers.getById(Customer.walkInId);
      return again.isSuccess ? again : Result.failure(created.failureOrNull!);
    }
    return Result.success(customer);
  }
}
