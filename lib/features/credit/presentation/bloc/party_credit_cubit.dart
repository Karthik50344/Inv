import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:inventrix/features/credit/domain/entities/effective_credit_limit.dart';
import 'package:inventrix/features/credit/domain/entities/party_credit_summary.dart';
import 'package:inventrix/features/credit/domain/usecases/get_party_credit_summary.dart';
import 'package:inventrix/features/credit/domain/usecases/set_credit_limit.dart';
import 'package:inventrix/features/payments/domain/entities/party_type.dart';
import 'package:inventrix/shared/presentation/view_status.dart';

/// How a customer or supplier gets its credit limit.
enum CreditLimitMode {
  /// No limit of its own: the default limit of its kind applies.
  useDefault,

  /// A limit of its own.
  custom,

  /// Unlimited, whatever the default is.
  unlimited,
}

/// State of the credit card on a customer or supplier screen.
final class PartyCreditState extends Equatable {
  /// Creates a state.
  const PartyCreditState({
    this.status = ViewStatus.initial,
    this.summary,
    this.busy = false,
    this.message,
  });

  /// Loading status.
  final ViewStatus status;

  /// The summary once loaded.
  final PartyCreditSummary? summary;

  /// Whether a change is being saved.
  final bool busy;

  /// One-shot message for the user (error or confirmation).
  final String? message;

  /// Copy with changes; [message] is cleared unless provided.
  PartyCreditState copyWith({
    ViewStatus? status,
    PartyCreditSummary? summary,
    bool? busy,
    String? message,
  }) => PartyCreditState(
    status: status ?? this.status,
    summary: summary ?? this.summary,
    busy: busy ?? this.busy,
    message: message,
  );

  @override
  List<Object?> get props => [status, summary, busy, message];
}

/// Loads the credit summary of one customer or supplier and changes their
/// credit limit.
class PartyCreditCubit extends Cubit<PartyCreditState> {
  /// Creates the cubit.
  PartyCreditCubit({
    required GetPartyCreditSummary getSummary,
    required SetCreditLimit setLimit,
  }) : _getSummary = getSummary,
       _setLimit = setLimit,
       super(const PartyCreditState());

  final GetPartyCreditSummary _getSummary;
  final SetCreditLimit _setLimit;
  PartyType? _type;
  String? _partyId;

  /// Loads (or reloads) the summary.
  Future<void> load(PartyType type, String partyId) async {
    _type = type;
    _partyId = partyId;
    emit(state.copyWith(status: ViewStatus.loading));
    final result = await _getSummary(type, partyId);
    if (isClosed) {
      return;
    }
    result.when(
      success: (summary) =>
          emit(PartyCreditState(status: ViewStatus.loaded, summary: summary)),
      failure: (failure) => emit(
        PartyCreditState(
          status: ViewStatus.failure,
          message: failure.userMessage,
        ),
      ),
    );
  }

  /// Sets the limit from [text]; blank removes the party's own limit (the
  /// default limit applies again, if there is one).
  Future<void> saveLimit(String text) => saveMode(
    text.trim().isEmpty ? CreditLimitMode.useDefault : CreditLimitMode.custom,
    amount: text,
  );

  /// Changes how the party gets its limit: the default, an amount of its own
  /// ([amount]) or unlimited.
  Future<void> saveMode(CreditLimitMode mode, {String amount = ''}) async {
    final type = _type;
    final id = _partyId;
    if (type == null || id == null || state.busy) {
      return;
    }
    if (mode == CreditLimitMode.custom && amount.trim().isEmpty) {
      emit(
        state.copyWith(
          message: 'Enter the credit limit as a number, like 5000.00.',
        ),
      );
      return;
    }
    emit(state.copyWith(busy: true));
    final result = switch (mode) {
      CreditLimitMode.unlimited => await _setLimit.unlimited(type, id),
      CreditLimitMode.useDefault => await _setLimit(type, id, ''),
      CreditLimitMode.custom => await _setLimit(type, id, amount),
    };
    if (isClosed) {
      return;
    }
    final failure = result.failureOrNull;
    if (failure != null) {
      emit(state.copyWith(busy: false, message: failure.userMessage));
      return;
    }
    await load(type, id);
    if (!isClosed) {
      final source = state.summary?.limitSource;
      emit(
        state.copyWith(
          message: switch (mode) {
            CreditLimitMode.unlimited => 'Credit limit set to unlimited.',
            CreditLimitMode.useDefault =>
              source == CreditLimitSource.defaultLimit
                  ? 'Now using the default credit limit.'
                  : 'Credit limit removed.',
            CreditLimitMode.custom => 'Credit limit saved.',
          },
        ),
      );
    }
  }
}
