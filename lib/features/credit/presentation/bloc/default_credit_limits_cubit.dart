import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:inventrix/features/credit/domain/usecases/default_credit_limits.dart';
import 'package:inventrix/features/payments/domain/entities/party_type.dart';
import 'package:inventrix/shared/domain/value_objects/money.dart';
import 'package:inventrix/shared/presentation/view_status.dart';

/// State of the "Default credit limits" settings screen.
final class DefaultCreditLimitsState extends Equatable {
  /// Creates a state.
  const DefaultCreditLimitsState({
    this.status = ViewStatus.initial,
    this.customerLimit,
    this.supplierLimit,
    this.busy = false,
    this.message,
    this.messageSerial = 0,
  });

  /// Loading status.
  final ViewStatus status;

  /// Default limit for customers; `null` when none.
  final Money? customerLimit;

  /// Default limit for suppliers; `null` when none.
  final Money? supplierLimit;

  /// Whether a change is being saved.
  final bool busy;

  /// One-shot message for the user.
  final String? message;

  /// Increases with every message so the same text can be shown twice.
  final int messageSerial;

  /// The limit of [type].
  Money? limitOf(PartyType type) =>
      type == PartyType.customer ? customerLimit : supplierLimit;

  @override
  List<Object?> get props => [
    status,
    customerLimit,
    supplierLimit,
    busy,
    message,
    messageSerial,
  ];
}

/// Loads and changes the default credit limit of customers and suppliers.
class DefaultCreditLimitsCubit extends Cubit<DefaultCreditLimitsState> {
  /// Creates the cubit.
  DefaultCreditLimitsCubit({required DefaultCreditLimits limits})
    : _limits = limits,
      super(const DefaultCreditLimitsState());

  final DefaultCreditLimits _limits;

  /// Loads both defaults.
  Future<void> load() async {
    emit(const DefaultCreditLimitsState(status: ViewStatus.loading));
    final customers = await _limits.get(PartyType.customer);
    final suppliers = await _limits.get(PartyType.supplier);
    if (isClosed) {
      return;
    }
    final failure = customers.failureOrNull ?? suppliers.failureOrNull;
    if (failure != null) {
      emit(
        DefaultCreditLimitsState(
          status: ViewStatus.failure,
          message: failure.userMessage,
        ),
      );
      return;
    }
    emit(
      DefaultCreditLimitsState(
        status: ViewStatus.loaded,
        customerLimit: customers.valueOrNull,
        supplierLimit: suppliers.valueOrNull,
      ),
    );
  }

  /// Sets the default for [type] from [text]; blank removes it.
  Future<void> save(PartyType type, String text) async {
    if (state.busy) {
      return;
    }
    emit(
      DefaultCreditLimitsState(
        status: state.status,
        customerLimit: state.customerLimit,
        supplierLimit: state.supplierLimit,
        busy: true,
        messageSerial: state.messageSerial,
      ),
    );
    final result = await _limits.set(type, text);
    if (isClosed) {
      return;
    }
    final failure = result.failureOrNull;
    final reloaded = await Future.wait([
      _limits.get(PartyType.customer),
      _limits.get(PartyType.supplier),
    ]);
    if (isClosed) {
      return;
    }
    emit(
      DefaultCreditLimitsState(
        status: ViewStatus.loaded,
        customerLimit: reloaded[0].valueOrNull,
        supplierLimit: reloaded[1].valueOrNull,
        message: failure != null
            ? failure.userMessage
            : text.trim().isEmpty
            ? 'Default credit limit removed.'
            : 'Default credit limit saved.',
        messageSerial: state.messageSerial + 1,
      ),
    );
  }
}
