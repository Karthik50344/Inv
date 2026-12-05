import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:inventrix/core/services/clock.dart';
import 'package:inventrix/features/credit/domain/entities/credit_exposure.dart';
import 'package:inventrix/features/credit/domain/entities/credit_period_figures.dart';
import 'package:inventrix/features/credit/domain/usecases/get_credit_exposure.dart';
import 'package:inventrix/features/credit/domain/usecases/get_credit_period_figures.dart';
import 'package:inventrix/features/payments/domain/entities/party_type.dart';

/// State of the dashboard credit section.
final class CreditExposureState extends Equatable {
  /// Creates a state.
  const CreditExposureState({
    this.loading = true,
    this.customers,
    this.suppliers,
    this.month,
    this.error,
  });

  /// Whether the figures are loading.
  final bool loading;

  /// Customer receivable credit.
  final CreditExposure? customers;

  /// Supplier payable credit.
  final CreditExposure? suppliers;

  /// Credit sales and collections of the current month.
  final CreditPeriodFigures? month;

  /// A problem to show.
  final String? error;

  @override
  List<Object?> get props => [loading, customers, suppliers, month, error];
}

/// Loads the credit exposure of customers and suppliers and this month's
/// credit sales and collections.
class CreditExposureCubit extends Cubit<CreditExposureState> {
  /// Creates the cubit.
  CreditExposureCubit({
    required GetCreditExposure exposure,
    required GetCreditPeriodFigures figures,
    required Clock clock,
  }) : _exposure = exposure,
       _figures = figures,
       _clock = clock,
       super(const CreditExposureState());

  final GetCreditExposure _exposure;
  final GetCreditPeriodFigures _figures;
  final Clock _clock;

  /// Reads the figures.
  Future<void> load() async {
    emit(const CreditExposureState());
    final now = _clock.now();
    final from = DateTime.utc(now.year, now.month);
    final to = DateTime.utc(now.year, now.month + 1);
    final customers = await _exposure(PartyType.customer);
    final suppliers = await _exposure(PartyType.supplier);
    final month = await _figures(from, to);
    if (isClosed) {
      return;
    }
    final failure =
        customers.failureOrNull ??
        suppliers.failureOrNull ??
        month.failureOrNull;
    emit(
      CreditExposureState(
        loading: false,
        customers: customers.valueOrNull,
        suppliers: suppliers.valueOrNull,
        month: month.valueOrNull,
        error: failure?.message,
      ),
    );
  }
}
