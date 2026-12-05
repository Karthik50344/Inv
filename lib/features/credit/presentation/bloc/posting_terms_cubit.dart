import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:inventrix/features/credit/domain/entities/credit_check.dart';
import 'package:inventrix/features/credit/domain/entities/credit_override.dart';
import 'package:inventrix/features/credit/domain/services/credit_enforcer.dart';
import 'package:inventrix/features/payments/domain/entities/party_type.dart';
import 'package:inventrix/features/payments/domain/entities/payment_method.dart';
import 'package:inventrix/features/payments/domain/entities/payment_plan.dart';
import 'package:inventrix/shared/domain/value_objects/money.dart';

/// What the "how is it paid" dialog shows while a sale or purchase is being
/// posted. All figures come from [PaymentPlan] and [CreditEnforcer]; the
/// dialog only displays them.
final class PostingTermsState extends Equatable {
  /// Creates a state.
  const PostingTermsState({
    required this.total,
    this.amounts = const {},
    this.plan = PaymentPlan.none,
    this.problem,
    this.check,
    this.checkError,
    this.checking = true,
    this.reason = '',
    this.mustPayInFull = false,
  });

  /// Counter sales to the walk-in customer must be paid in full unless the
  /// owner allows credit sales to it.
  final bool mustPayInFull;

  /// The document total.
  final Money total;

  /// The typed text per payment method id.
  final Map<String, String> amounts;

  /// The payments the typed amounts make up.
  final PaymentPlan plan;

  /// Why the typed amounts cannot be used (`null` when they can).
  final String? problem;

  /// The credit position after the unpaid part (`null` until known).
  final CreditCheck? check;

  /// Why the credit position could not be read (the posting is then not
  /// offered: the limit fails closed).
  final String? checkError;

  /// Whether the credit position is being read.
  final bool checking;

  /// The override reason typed so far.
  final String reason;

  /// Money paid now (zero when the amounts are invalid).
  Money get paid => problem == null ? plan.paidTotal(total) : total - total;

  /// The credit (pay later) amount, `null` when the amounts are invalid.
  Money? get credit => problem == null ? plan.creditFor(total) : null;

  /// Whether the unpaid part would go over the limit.
  bool get needsOverride => check?.status == CreditStatus.exceeded;

  /// The override typed by the user.
  CreditOverrideRequest get overrideRequest =>
      CreditOverrideRequest(reason: reason);

  /// Whether the typed payments leave an unpaid rest that is not allowed.
  bool get unpaidNotAllowed =>
      mustPayInFull && problem == null && (credit?.isPositive ?? false);

  /// Whether posting can be confirmed now.
  bool get canConfirm =>
      !unpaidNotAllowed &&
      problem == null &&
      !checking &&
      checkError == null &&
      check != null &&
      (!needsOverride || overrideRequest.isValid);

  /// Copy with new typed values; the credit position is kept until the next
  /// evaluation.
  PostingTermsState copyWith({
    Map<String, String>? amounts,
    PaymentPlan? plan,
    String? reason,
    bool? checking,
  }) => PostingTermsState(
    total: total,
    amounts: amounts ?? this.amounts,
    plan: plan ?? this.plan,
    problem: problem,
    check: check,
    checkError: checkError,
    checking: checking ?? this.checking,
    reason: reason ?? this.reason,
    mustPayInFull: mustPayInFull,
  );

  /// The typed amounts cannot be used.
  PostingTermsState withProblem(String message) => PostingTermsState(
    total: total,
    amounts: amounts,
    plan: plan,
    problem: message,
    checking: false,
    reason: reason,
    mustPayInFull: mustPayInFull,
  );

  /// The credit position is known.
  PostingTermsState withCheck(CreditCheck value) => PostingTermsState(
    total: total,
    amounts: amounts,
    plan: plan,
    check: value,
    checking: false,
    reason: reason,
    mustPayInFull: mustPayInFull,
  );

  /// The credit position could not be read.
  PostingTermsState withCheckError(String message) => PostingTermsState(
    total: total,
    amounts: amounts,
    plan: plan,
    checkError: message,
    checking: false,
    reason: reason,
    mustPayInFull: mustPayInFull,
  );

  @override
  List<Object?> get props => [
    total,
    amounts,
    plan,
    problem,
    check,
    checkError,
    checking,
    reason,
    mustPayInFull,
  ];
}

/// Runs the live credit preview of the "how is it paid" dialog: whenever an
/// amount changes the plan is rebuilt and the unpaid part is evaluated by
/// [CreditEnforcer.preview], the same rule that is enforced at posting.
class PostingTermsCubit extends Cubit<PostingTermsState> {
  /// Creates the cubit for a document of [total] with [partyId].
  PostingTermsCubit({
    required CreditEnforcer enforcer,
    required PartyType partyType,
    required String partyId,
    required Money total,
    required List<PaymentMethod> methods,
    bool mustPayInFull = false,
  }) : _enforcer = enforcer,
       _partyType = partyType,
       _partyId = partyId,
       _methods = methods,
       super(PostingTermsState(total: total, mustPayInFull: mustPayInFull));

  final CreditEnforcer _enforcer;
  final PartyType _partyType;
  final String _partyId;
  final List<PaymentMethod> _methods;
  int _generation = 0;

  /// Reads the starting position (nothing paid: everything on credit).
  Future<void> start() => _evaluate(state.amounts);

  /// Sets the typed amount of one payment method.
  Future<void> setAmount(String methodId, String text) =>
      _evaluate({...state.amounts, methodId: text});

  /// Pays the whole total with one method and nothing with the others.
  Future<void> payFull(String methodId) =>
      _evaluate({methodId: state.total.toPlainString()});

  /// Sets the override reason.
  void setReason(String text) => emit(state.copyWith(reason: text));

  Future<void> _evaluate(Map<String, String> amounts) async {
    final generation = ++_generation;
    final total = state.total;
    final lines = <PaymentPlanLine>[];
    String? problem;
    for (final method in _methods) {
      final text = (amounts[method.id] ?? '').trim();
      if (text.isEmpty) {
        continue;
      }
      final amount = Money.tryParse(
        text,
        currencyCode: total.currencyCode,
        decimalPlaces: total.decimalPlaces,
      );
      if (amount == null || amount.isNegative) {
        problem ??=
            'Enter ${method.name} as a number such as 250 or 250.50.';
        continue;
      }
      if (amount.isZero) {
        continue;
      }
      lines.add(PaymentPlanLine(methodId: method.id, amount: amount));
    }
    final plan = PaymentPlan(lines);
    problem ??= plan.problemFor(total);
    final typed = state.copyWith(amounts: amounts, plan: plan);
    if (problem != null) {
      emit(typed.withProblem(problem));
      return;
    }
    emit(
      PostingTermsState(
        total: total,
        amounts: amounts,
        plan: plan,
        reason: state.reason,
        mustPayInFull: state.mustPayInFull,
      ),
    );
    final result = await _enforcer.preview(
      type: _partyType,
      partyId: _partyId,
      unpaid: plan.creditFor(total),
    );
    if (isClosed || generation != _generation) {
      return;
    }
    result.when(
      success: (check) => emit(state.withCheck(check)),
      failure: (failure) => emit(state.withCheckError(failure.userMessage)),
    );
  }
}
