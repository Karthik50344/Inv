import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:inventrix/core/errors/failure.dart';
import 'package:inventrix/core/result/result.dart';
import 'package:inventrix/features/credit/domain/entities/credit_check.dart';
import 'package:inventrix/features/credit/domain/entities/credit_override.dart';
import 'package:inventrix/features/credit/domain/services/credit_limit_guard.dart';
import 'package:inventrix/features/payments/domain/entities/party_type.dart';
import 'package:inventrix/shared/domain/enums/document_status.dart';
import 'package:inventrix/features/products/presentation/bloc/product_detail_cubit.dart';
import 'package:inventrix/features/purchases/domain/entities/purchase_invoice.dart';
import 'package:inventrix/features/purchases/domain/repositories/purchase_repository.dart';
import 'package:inventrix/features/purchases/domain/usecases/post_purchase.dart';
import 'package:inventrix/features/purchases/domain/usecases/transition_purchase.dart';
import 'package:inventrix/features/purchases/domain/usecases/void_purchase.dart';
import 'package:inventrix/features/settings/domain/repositories/settings_repository.dart';

/// State of the purchase detail screen.
final class PurchaseDetailState extends Equatable {
  /// Creates a state.
  const PurchaseDetailState({
    this.status = DetailStatus.loading,
    this.invoice,
    this.approvalRequired = false,
    this.busy = false,
    this.message,
    this.credit,
    this.creditBlock,
  });

  /// Load status.
  final DetailStatus status;

  /// The invoice.
  final PurchaseInvoice? invoice;

  /// Whether purchases need approval before posting.
  final bool approvalRequired;

  /// Whether a workflow action is running.
  final bool busy;

  /// One-shot user-facing message (result of the last action).
  final String? message;

  /// Credit-limit preview of this document (before it is posted).
  final CreditCheck? credit;

  /// One-shot: posting was refused because of the credit limit; the screen
  /// offers an override.
  final CreditLimitExceededFailure? creditBlock;

  /// Copy with changes; [message] is cleared unless provided.
  PurchaseDetailState copyWith({
    DetailStatus? status,
    PurchaseInvoice? invoice,
    bool? approvalRequired,
    bool? busy,
    String? message,
    CreditCheck? credit,
    bool clearCredit = false,
    CreditLimitExceededFailure? creditBlock,
  }) => PurchaseDetailState(
    status: status ?? this.status,
    invoice: invoice ?? this.invoice,
    approvalRequired: approvalRequired ?? this.approvalRequired,
    busy: busy ?? this.busy,
    message: message,
    credit: clearCredit ? null : (credit ?? this.credit),
    creditBlock: creditBlock,
  );

  @override
  List<Object?> get props => [
    status,
    invoice,
    approvalRequired,
    busy,
    message,
    credit,
    creditBlock,
  ];
}

/// Loads one purchase and runs its workflow actions.
class PurchaseDetailCubit extends Cubit<PurchaseDetailState> {
  /// Creates the cubit.
  PurchaseDetailCubit({
    required PurchaseRepository purchases,
    required SettingsRepository settings,
    required TransitionPurchase transition,
    required PostPurchase post,
    CreditLimitGuard? credit,
    required VoidPurchase voidPurchase,
  }) : _purchases = purchases,
       _settings = settings,
       _transition = transition,
       _post = post,
       _credit = credit,
       _void = voidPurchase,
       super(const PurchaseDetailState());

  final PurchaseRepository _purchases;
  final SettingsRepository _settings;
  final TransitionPurchase _transition;
  final PostPurchase _post;
  final CreditLimitGuard? _credit;
  final VoidPurchase _void;
  String? _id;

  /// Loads purchase [id]; unknown ids end in [DetailStatus.notFound].
  Future<void> load(String id) async {
    _id = id;
    emit(const PurchaseDetailState());
    final invoice = await _purchases.getById(id);
    final approval = await _settings.isPurchaseApprovalRequired();
    if (isClosed) {
      return;
    }
    final failure = invoice.failureOrNull ?? approval.failureOrNull;
    if (failure != null) {
      emit(
        PurchaseDetailState(
          status: failure is NotFoundFailure
              ? DetailStatus.notFound
              : DetailStatus.failure,
          message: failure.userMessage,
        ),
      );
      return;
    }
    emit(
      PurchaseDetailState(
        status: DetailStatus.loaded,
        invoice: invoice.valueOrNull,
        approvalRequired: approval.valueOrNull ?? false,
      ),
    );
    await _previewCredit();
  }

  /// Submits the draft for approval.
  Future<void> submit() => _run(
    () => _transition(_requireId, PurchaseAction.submit),
    'Submitted for approval',
  );

  /// Approves a pending purchase.
  Future<void> approve() =>
      _run(() => _transition(_requireId, PurchaseAction.approve), 'Approved');

  /// Sends a pending purchase back to draft.
  Future<void> reopen() => _run(
    () => _transition(_requireId, PurchaseAction.reopen),
    'Returned to draft',
  );

  /// Cancels a purchase that was never posted.
  Future<void> cancel() =>
      _run(() => _transition(_requireId, PurchaseAction.cancel), 'Cancelled');

  /// Posts the purchase, adding its lines to stock.
  ///
  /// With a [creditOverride] a purchase that exceeds the supplier's credit
  /// limit is posted anyway and the override is recorded.
  Future<void> post({CreditOverrideRequest? creditOverride}) => _run(
    () => _post(_requireId, creditOverride: creditOverride),
    'Posted. Stock has been updated',
  );

  /// Voids the posted purchase, reversing its stock.
  Future<void> voidPurchase(String reason) => _run(
    () => _void(_requireId, reason: reason),
    'Voided. Stock has been reversed',
  );

  String get _requireId => _id!;

  Future<void> _run(
    Future<Result<PurchaseInvoice>> Function() action,
    String successMessage,
  ) async {
    if (_id == null || state.busy) {
      return;
    }
    emit(state.copyWith(busy: true));
    final result = await action();
    if (isClosed) {
      return;
    }
    result.when(
      success: (invoice) => emit(
        state.copyWith(
          invoice: invoice,
          clearCredit: true,
          busy: false,
          message: '$successMessage.',
        ),
      ),
      failure: (failure) => emit(
        failure is CreditLimitExceededFailure
            ? state.copyWith(busy: false, creditBlock: failure)
            : state.copyWith(busy: false, message: failure.userMessage),
      ),
    );
  }

  /// Shows how close the customer or supplier is to the credit limit before
  /// the document is posted. Advisory only: posting re-checks everything.
  Future<void> _previewCredit() async {
    final guard = _credit;
    final invoice = state.invoice;
    if (guard == null ||
        invoice == null ||
        !invoice.status.canTransitionTo(DocumentStatus.posted)) {
      return;
    }
    final partyId = invoice.supplierId;
    final result = await guard.preview(
      type: PartyType.supplier,
      partyId: partyId,
      increase: invoice.totals.total,
    );
    final check = result.valueOrNull;
    if (!isClosed && check != null) {
      emit(state.copyWith(credit: check));
    }
  }
}
