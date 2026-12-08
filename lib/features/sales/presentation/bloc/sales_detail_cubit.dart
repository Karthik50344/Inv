import 'package:inventrix/core/errors/failure.dart';
import 'package:inventrix/features/customers/domain/entities/customer.dart';
import 'package:inventrix/features/customers/domain/repositories/walk_in_credit_policy.dart';
import 'package:inventrix/features/payments/domain/entities/payment_method.dart';
import 'package:inventrix/features/payments/domain/repositories/payment_method_repository.dart';
import 'package:inventrix/features/sales/domain/usecases/post_walk_in_sale.dart';
import 'package:inventrix/features/credit/domain/entities/credit_override.dart';
import 'package:inventrix/features/sales/domain/services/invoice_extras.dart';
import 'package:inventrix/features/sales/domain/services/invoice_layout.dart';
import 'package:inventrix/features/settings/domain/entities/business_profile.dart';
import 'package:inventrix/features/credit/domain/services/credit_enforcer.dart';
import 'package:inventrix/features/credit/presentation/bloc/posting_terms_cubit.dart';
import 'package:inventrix/features/payments/domain/entities/party_type.dart';
import 'package:inventrix/features/payments/domain/entities/payment_plan.dart';
import 'package:inventrix/features/sales/domain/usecases/post_sale_with_payments.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:inventrix/core/result/result.dart';
import 'package:inventrix/shared/domain/enums/document_status.dart';
import 'package:inventrix/features/products/presentation/bloc/product_detail_cubit.dart';
import 'package:inventrix/features/sales/domain/entities/sales_invoice.dart';
import 'package:inventrix/features/sales/domain/repositories/sales_repository.dart';
import 'package:inventrix/features/sales/domain/usecases/post_sale.dart';
import 'package:inventrix/features/sales/domain/usecases/share_invoice_pdf.dart';
import 'package:inventrix/features/sales/domain/usecases/transition_sale.dart';
import 'package:inventrix/features/sales/domain/usecases/void_sale.dart';
import 'package:inventrix/features/settings/domain/repositories/settings_repository.dart';

/// State of the sale detail screen.
final class SalesDetailState extends Equatable {
  /// Creates a state.
  const SalesDetailState({
    this.status = DetailStatus.loading,
    this.invoice,
    this.approvalRequired = false,
    this.busy = false,
    this.message,
    this.paymentMethods = const [],
    this.walkInCreditAllowed = false,
    this.customerInfo,
    this.business,
  });

  /// Customer address, phone and tax id as they are today (for display).
  final InvoiceCustomerInfo? customerInfo;

  /// The business details printed on the invoice.
  final BusinessProfile? business;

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
    List<PaymentMethod>? paymentMethods,
    bool? walkInCreditAllowed,
    InvoiceCustomerInfo? customerInfo,
    BusinessProfile? business,
  }) => SalesDetailState(
    status: status ?? this.status,
    invoice: invoice ?? this.invoice,
    approvalRequired: approvalRequired ?? this.approvalRequired,
    busy: busy ?? this.busy,
    message: message,
    paymentMethods: paymentMethods ?? this.paymentMethods,
    walkInCreditAllowed: walkInCreditAllowed ?? this.walkInCreditAllowed,
    customerInfo: customerInfo ?? this.customerInfo,
    business: business ?? this.business,
  );

  @override
  List<Object?> get props => [
    status,
    invoice,
    approvalRequired,
    busy,
    message,
    paymentMethods,
    walkInCreditAllowed,
    customerInfo,
    business,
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
    required VoidSale voidSale,
    required ShareInvoicePdf shareInvoice,
    PostWalkInSale? postWalkIn,
    PaymentMethodRepository? paymentMethods,
    WalkInCreditPolicy? walkInPolicy,
    PostSaleWithPayments? postWithPayments,
    CreditEnforcer? credit,
    InvoiceExtras extras = const InvoiceExtras(),
  }) : _sales = sales,
       _extras = extras,
       _settings = settings,
       _transition = transition,
       _post = post,
       _void = voidSale,
       _share = shareInvoice,
       _postWalkIn = postWalkIn,
       _paymentMethods = paymentMethods,
       _walkInPolicy = walkInPolicy,
       _postWithPayments = postWithPayments,
       _credit = credit,
       super(const SalesDetailState());

  final SalesRepository _sales;
  final SettingsRepository _settings;
  final TransitionSale _transition;
  final PostSale _post;
  final VoidSale _void;
  final ShareInvoicePdf _share;
  final PostWalkInSale? _postWalkIn;
  final PaymentMethodRepository? _paymentMethods;
  final WalkInCreditPolicy? _walkInPolicy;
  final PostSaleWithPayments? _postWithPayments;
  final CreditEnforcer? _credit;
  final InvoiceExtras _extras;
  String? _id;

  /// Whether a sale to a registered customer can be posted with payments
  /// chosen at billing (Pay now / Pay later) and a credit check.
  bool get supportsPaymentTerms =>
      _postWithPayments != null &&
      _credit != null &&
      _paymentMethods != null;

  /// The cubit behind the "how is it paid" dialog of [invoice]; the invoice
  /// must have a registered customer.
  PostingTermsCubit createTermsCubit(SalesInvoice invoice) => PostingTermsCubit(
    enforcer: _credit!,
    partyType: PartyType.customer,
    partyId: invoice.customerId!,
    total: invoice.totals.total,
    methods: state.paymentMethods,
    // A counter sale is paid in full unless credit sales are allowed.
    mustPayInFull:
        invoice.customerId == Customer.walkInId && !state.walkInCreditAllowed,
  );

  /// Posts the sale of a registered customer with the payments taken now;
  /// whatever they do not cover stays on credit. [override] approves going
  /// over the credit limit.
  Future<void> postWithTerms({
    required PaymentPlan plan,
    CreditOverrideRequest? override,
  }) => _run(
    () => _postWithPayments!(_requireId, plan: plan, override: override),
    'Posted. Stock has been reduced',
  );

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
    await _loadPrintDetails();
  }

  /// Loads what the page shows besides the stored invoice: the business
  /// profile and the customer's current address / tax id. Failures leave
  /// those blocks out.
  Future<void> _loadPrintDetails() async {
    final invoice = state.invoice;
    if (invoice == null) {
      return;
    }
    final business = (await _settings.getBusinessProfile()).valueOrNull;
    final customer = await _extras.customerOf(invoice);
    if (isClosed) {
      return;
    }
    emit(state.copyWith(business: business, customerInfo: customer));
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
  /// For a counter sale to the walk-in customer, [walkInPaymentMethodId] is
  /// the method the customer paid with: the payment is recorded together
  /// with the posting. Leave it `null` only to sell on credit (when the
  /// business allows it).
  Future<void> post({String? walkInPaymentMethodId}) => _run(() {
    final walkIn = _postWalkIn;
    if (walkIn != null && state.isWalkInSale) {
      return walkIn(_requireId, paymentMethodId: walkInPaymentMethodId);
    }
    return _post(_requireId);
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
          busy: false,
          message: '$successMessage.',
        ),
      ),
      failure: (failure) =>
          emit(state.copyWith(busy: false, message: failure.userMessage)),
    );
  }

  /// Loads what the post dialogs need: the payment methods (counter sales
  /// and sales to registered customers) and the walk-in credit setting.
  Future<void> _loadWalkInOptions() async {
    final invoice = state.invoice;
    if (invoice == null ||
        !invoice.status.canTransitionTo(DocumentStatus.posted)) {
      return;
    }
    final isWalkIn = invoice.customerId == Customer.walkInId;
    if (!isWalkIn && !(supportsPaymentTerms && invoice.customerId != null)) {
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
}
