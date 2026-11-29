import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:inventrix/core/errors/failure.dart';
import 'package:inventrix/core/result/result.dart';
import 'package:inventrix/features/credit/domain/entities/credit_check.dart';
import 'package:inventrix/features/credit/domain/entities/credit_override.dart';
import 'package:inventrix/features/credit/domain/services/credit_limit_guard.dart';
import 'package:inventrix/features/customers/domain/entities/customer.dart';
import 'package:inventrix/features/customers/domain/repositories/walk_in_credit_policy.dart';
import 'package:inventrix/features/payments/domain/entities/party_type.dart';
import 'package:inventrix/features/payments/domain/entities/payment_method.dart';
import 'package:inventrix/features/payments/domain/repositories/payment_method_repository.dart';
import 'package:inventrix/features/products/presentation/bloc/product_detail_cubit.dart';
import 'package:inventrix/features/sales/domain/entities/sales_invoice.dart';
import 'package:inventrix/features/sales/domain/repositories/sales_repository.dart';
import 'package:inventrix/features/sales/domain/usecases/post_sale.dart';
import 'package:inventrix/features/sales/domain/usecases/post_walk_in_sale.dart';
import 'package:inventrix/features/sales/domain/usecases/share_invoice_pdf.dart';
import 'package:inventrix/features/sales/domain/usecases/transition_sale.dart';
import 'package:inventrix/features/sales/domain/usecases/void_sale.dart';
import 'package:inventrix/features/settings/domain/repositories/settings_repository.dart';
import 'package:inventrix/shared/domain/enums/document_status.dart';

/// State of the sale detail screen.
final class SalesDetailState extends Equatable {
  /// Creates a state.
  const SalesDetailState({
    this.status = DetailStatus.loading,
    this.invoice,
    this.approvalRequired = false,
    this.busy = false,
    this.message,
    this.credit,
    this.creditBlock,
    this.paymentMethods = const [],
    this.walkInCreditAllowed = false,
  });

  /// Load status.
  final DetailStatus status;

  /// The invoice.
  final SalesInvoice? invoice;

  /// Whether sales need approval before posting.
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

  /// Payment methods to choose from when posting a counter sale.
  final List<PaymentMethod> paymentMethods;

  /// Whether the business allows credit sales to the walk-in customer.
  final bool walkInCreditAllowed;

  /// Whether this is a counter sale to the built-in walk-in customer.
  bool get isWalkInSale => invoice?.customerId == Customer.walkInId;

  /// Copy with changes; [message] is cleared unless provided.
  SalesDetailState copyWith({
    DetailStatus? status,
    SalesInvoice? invoice,
    bool? approvalRequired,
    bool? busy,
    String? message,
    CreditCheck? credit,
    bool clearCredit = false,
    CreditLimitExceededFailure? creditBlock,
    List<PaymentMethod>? paymentMethods,
    bool? walkInCreditAllowed,
  }) => SalesDetailState(
    status: status ?? this.status,
    invoice: invoice ?? this.invoice,
    approvalRequired: approvalRequired ?? this.approvalRequired,
    busy: busy ?? this.busy,
    message: message,
    credit: clearCredit ? null : (credit ?? this.credit),
    creditBlock: creditBlock,
    paymentMethods: paymentMethods ?? this.paymentMethods,
    walkInCreditAllowed: walkInCreditAllowed ?? this.walkInCreditAllowed,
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
    paymentMethods,
    walkInCreditAllowed,
  ];
}

/// Loads one sale and runs its workflow actions.
class SalesDetailCubit extends Cubit<SalesDetailState> {
  /// Creates the cubit.
  SalesDetailCubit({
    required SalesRepository sales,
    required SettingsRepository settings,
    required TransitionSale transition,
    required PostSale post,
    required VoidSale voidSale, required ShareInvoicePdf shareInvoice, CreditLimitGuard? credit,
    PostWalkInSale? postWalkIn,
    PaymentMethodRepository? paymentMethods,
    WalkInCreditPolicy? walkInPolicy,
  }) : _sales = sales,
       _settings = settings,
       _transition = transition,
       _post = post,
       _credit = credit,
       _void = voidSale,
       _share = shareInvoice,
       _postWalkIn = postWalkIn,
       _paymentMethods = paymentMethods,
       _walkInPolicy = walkInPolicy,
       super(const SalesDetailState());

  final SalesRepository _sales;
  final SettingsRepository _settings;
  final TransitionSale _transition;
  final PostSale _post;
  final CreditLimitGuard? _credit;
  final VoidSale _void;
  final ShareInvoicePdf _share;
  final PostWalkInSale? _postWalkIn;
  final PaymentMethodRepository? _paymentMethods;
  final WalkInCreditPolicy? _walkInPolicy;
  String? _id;

  /// Loads sale [id]; unknown ids end in [DetailStatus.notFound].
  Future<void> load(String id) async {
    _id = id;
    emit(const SalesDetailState());
    final invoice = await _sales.getById(id);
    final approval = await _settings.isSalesApprovalRequired();
    if (isClosed) {
      return;
    }
    final failure = invoice.failureOrNull ?? approval.failureOrNull;
    if (failure != null) {
      emit(
        SalesDetailState(
          status: failure is NotFoundFailure
              ? DetailStatus.notFound
              : DetailStatus.failure,
          message: failure.userMessage,
        ),
      );
      return;
    }
    emit(
      SalesDetailState(
        status: DetailStatus.loaded,
        invoice: invoice.valueOrNull,
        approvalRequired: approval.valueOrNull ?? false,
      ),
    );
    await _loadWalkInOptions();
    await _previewCredit();
  }

  /// Submits the draft for approval.
  Future<void> submit() => _run(
    () => _transition(_requireId, SaleAction.submit),
    'Submitted for approval',
  );

  /// Approves a pending sale.
  Future<void> approve() =>
      _run(() => _transition(_requireId, SaleAction.approve), 'Approved');

  /// Sends a pending sale back to draft.
  Future<void> reopen() => _run(
    () => _transition(_requireId, SaleAction.reopen),
    'Returned to draft',
  );

  /// Cancels a sale that was never posted.
  Future<void> cancel() =>
      _run(() => _transition(_requireId, SaleAction.cancel), 'Cancelled');

  /// Posts the sale, adding its lines to stock.
  ///
  /// With a [creditOverride] a sale that exceeds the customer's credit limit
  /// is posted anyway and the override is recorded.
  ///
  /// For a counter sale to the walk-in customer, [walkInPaymentMethodId] is
  /// the method the customer paid with: the payment is recorded together
  /// with the posting. Leave it `null` only to sell on credit (when the
  /// business allows it).
  Future<void> post({
    CreditOverrideRequest? creditOverride,
    String? walkInPaymentMethodId,
  }) => _run(() {
    final walkIn = _postWalkIn;
    if (walkIn != null && state.isWalkInSale) {
      return walkIn(
        _requireId,
        paymentMethodId: walkInPaymentMethodId,
        creditOverride: creditOverride,
      );
    }
    return _post(_requireId, creditOverride: creditOverride);
  }, 'Posted. Stock has been reduced');

  /// Voids the posted sale, reversing its stock.
  Future<void> voidSale(String reason) => _run(
    () => _void(_requireId, reason: reason),
    'Voided. Stock has been put back',
  );

  /// Shares the invoice as a PDF through the system share sheet. Only a
  /// failure is reported; the share sheet is the confirmation.
  Future<void> sharePdf() async {
    if (_id == null || state.busy) {
      return;
    }
    emit(state.copyWith(busy: true));
    final result = await _share(_requireId);
    if (isClosed) {
      return;
    }
    emit(
      state.copyWith(
        busy: false,
        message: result.failureOrNull?.userMessage,
      ),
    );
  }

  String get _requireId => _id!;

  Future<void> _run(
    Future<Result<SalesInvoice>> Function() action,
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

  /// Loads what the post dialog of a counter sale needs.
  Future<void> _loadWalkInOptions() async {
    final invoice = state.invoice;
    if (invoice == null ||
        invoice.customerId != Customer.walkInId ||
        !invoice.status.canTransitionTo(DocumentStatus.posted)) {
      return;
    }
    final methods = await _paymentMethods?.list();
    final allowed = await _walkInPolicy?.isCreditAllowed();
    if (isClosed) {
      return;
    }
    emit(
      state.copyWith(
        paymentMethods: methods?.valueOrNull,
        walkInCreditAllowed: allowed?.valueOrNull ?? false,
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
    final partyId = invoice.customerId;
    if (partyId == null) {
      return;
    }
    final result = await guard.preview(
      type: PartyType.customer,
      partyId: partyId,
      increase: invoice.totals.total,
    );
    final check = result.valueOrNull;
    if (!isClosed && check != null) {
      emit(state.copyWith(credit: check));
    }
  }
}
