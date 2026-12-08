import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:inventrix/core/errors/failure.dart';
import 'package:inventrix/features/credit/domain/entities/credit_override.dart';
import 'package:inventrix/features/customers/domain/repositories/walk_in_credit_policy.dart';
import 'package:inventrix/features/payments/domain/entities/payment_method.dart';
import 'package:inventrix/features/payments/domain/repositories/payment_method_repository.dart';
import 'package:inventrix/features/pos/domain/receipt/pos_sale_receipt.dart';
import 'package:inventrix/features/pos/domain/receipt/receipt_document.dart';
import 'package:inventrix/features/pos/domain/repositories/pos_settings_repository.dart';
import 'package:inventrix/features/pos/domain/services/pos_payment_calculator.dart';
import 'package:inventrix/features/pos/domain/usecases/pos_receipt_service.dart';
import 'package:inventrix/features/pos/domain/usecases/post_pos_sale.dart';
import 'package:inventrix/features/sales/domain/entities/sales_input.dart';
import 'package:inventrix/features/settings/domain/repositories/settings_repository.dart';
import 'package:inventrix/shared/domain/value_objects/currency_config.dart';
import 'package:inventrix/shared/domain/value_objects/money.dart';

/// Stage of the checkout sheet.
enum PosCheckoutStatus {
  /// Loading payment methods and rules.
  loading,

  /// The cashier is entering payments.
  ready,

  /// The sale is being posted.
  submitting,

  /// The sale is saved. Nothing can be posted again from this checkout.
  completed,

  /// The checkout could not be prepared.
  failure,
}

/// Progress of printing or sharing the receipt of the completed sale.
enum PosPrintStatus {
  /// Nothing started.
  idle,

  /// Sending to the printer.
  printing,

  /// The printer (or the system dialog) accepted the receipt.
  printed,

  /// It did not print; the sale itself is unaffected.
  failed,
}

/// Money typed for one payment method.
final class PosEntryDraft extends Equatable {
  /// Creates a draft.
  const PosEntryDraft({required this.methodId, this.text = ''});

  /// The payment method.
  final String methodId;

  /// The amount as typed.
  final String text;

  /// Copy with changes.
  PosEntryDraft copyWith({String? methodId, String? text}) => PosEntryDraft(
    methodId: methodId ?? this.methodId,
    text: text ?? this.text,
  );

  @override
  List<Object?> get props => [methodId, text];
}

/// State of the checkout.
final class PosCheckoutState extends Equatable {
  /// Creates a state.
  const PosCheckoutState({
    this.status = PosCheckoutStatus.loading,
    this.methods = const [],
    this.cashMethodId = PosCheckoutCubit.defaultCashMethodId,
    this.entries = const [],
    this.total,
    this.summary,
    this.payLaterAllowed = false,
    this.message,
    this.creditFailure,
    this.receipt,
    this.printStatus = PosPrintStatus.idle,
    this.printMessage,
  });

  /// Stage.
  final PosCheckoutStatus status;

  /// Active payment methods.
  final List<PaymentMethod> methods;

  /// The method that can be over-tendered (gives change).
  final String cashMethodId;

  /// What is typed per method.
  final List<PosEntryDraft> entries;

  /// Amount to pay.
  final Money? total;

  /// What the entries mean (change, balance, problems).
  final PosPaymentSummary? summary;

  /// Whether part of the total may stay unpaid.
  final bool payLaterAllowed;

  /// Latest error to show.
  final String? message;

  /// Set when the sale stopped at a customer's credit limit and may be
  /// approved with a reason.
  final CreditLimitExceededFailure? creditFailure;

  /// The receipt of the completed sale.
  final PosSaleReceipt? receipt;

  /// Printing progress.
  final PosPrintStatus printStatus;

  /// Printing result text.
  final String? printMessage;

  /// Whether the sale can be confirmed now.
  bool get canComplete =>
      status == PosCheckoutStatus.ready &&
      summary != null &&
      summary!.isValid &&
      total != null;

  /// Name of method [id].
  String methodName(String id) {
    for (final m in methods) {
      if (m.id == id) {
        return m.name;
      }
    }
    return id;
  }

  /// Copy with changes.
  PosCheckoutState copyWith({
    PosCheckoutStatus? status,
    List<PaymentMethod>? methods,
    String? cashMethodId,
    List<PosEntryDraft>? entries,
    Money? total,
    PosPaymentSummary? summary,
    bool? payLaterAllowed,
    String? message,
    bool clearMessage = false,
    CreditLimitExceededFailure? creditFailure,
    bool clearCreditFailure = false,
    PosSaleReceipt? receipt,
    PosPrintStatus? printStatus,
    String? printMessage,
    bool clearPrintMessage = false,
  }) => PosCheckoutState(
    status: status ?? this.status,
    methods: methods ?? this.methods,
    cashMethodId: cashMethodId ?? this.cashMethodId,
    entries: entries ?? this.entries,
    total: total ?? this.total,
    summary: summary ?? this.summary,
    payLaterAllowed: payLaterAllowed ?? this.payLaterAllowed,
    message: clearMessage ? null : (message ?? this.message),
    creditFailure: clearCreditFailure
        ? null
        : (creditFailure ?? this.creditFailure),
    receipt: receipt ?? this.receipt,
    printStatus: printStatus ?? this.printStatus,
    printMessage: clearPrintMessage
        ? null
        : (printMessage ?? this.printMessage),
  );

  @override
  List<Object?> get props => [
    status,
    methods,
    cashMethodId,
    entries,
    total,
    summary,
    payLaterAllowed,
    message,
    creditFailure,
    receipt,
    printStatus,
    printMessage,
  ];
}

/// Takes the payment for a POS cart and posts the sale.
///
/// The sale is posted by [PostPosSale] (one transaction through the existing
/// sales workflow). This cubit makes sure that happens **once**: a flag set
/// before the first await rejects a second tap while the first is running,
/// and a completed checkout refuses any further posting.
///
/// Printing is a separate step that starts only after the sale is saved; a
/// printer problem is reported but can never undo or repeat the sale.
class PosCheckoutCubit extends Cubit<PosCheckoutState> {
  /// Creates the cubit.
  PosCheckoutCubit({
    required PostPosSale post,
    required PaymentMethodRepository methods,
    required WalkInCreditPolicy walkInPolicy,
    required SettingsRepository settings,
    required PosSettingsRepository posSettings,
    required PosReceiptService receipts,
  }) : _post = post,
       _methods = methods,
       _walkInPolicy = walkInPolicy,
       _settings = settings,
       _posSettings = posSettings,
       _receipts = receipts,
       super(const PosCheckoutState());

  /// Id of the built-in cash method.
  static const String defaultCashMethodId = 'pm-cash';

  final PostPosSale _post;
  final PaymentMethodRepository _methods;
  final WalkInCreditPolicy _walkInPolicy;
  final SettingsRepository _settings;
  final PosSettingsRepository _posSettings;
  final PosReceiptService _receipts;

  CurrencyConfig? _currency;
  bool _inFlight = false;
  bool _printing = false;

  /// Prepares a checkout of [total]. [registeredCustomer] says whether a
  /// customer other than the walk-in customer is chosen (who may pay part
  /// now and the rest later, within the credit rules).
  Future<void> open({
    required Money total,
    required bool registeredCustomer,
  }) async {
    if (_inFlight) {
      return;
    }
    emit(PosCheckoutState(total: total));
    final methods = await _methods.list();
    final currency = await _settings.getCurrencyConfig();
    final walkIn = await _walkInPolicy.isCreditAllowed();
    final failure =
        methods.failureOrNull ?? currency.failureOrNull ?? walkIn.failureOrNull;
    if (failure != null) {
      emit(
        state.copyWith(
          status: PosCheckoutStatus.failure,
          message: failure.userMessage,
        ),
      );
      return;
    }
    _currency = currency.valueOrNull;
    final list = methods.valueOrNull!;
    if (list.isEmpty) {
      emit(
        state.copyWith(
          status: PosCheckoutStatus.failure,
          message: 'No payment method is set up. Add one in Payments first.',
        ),
      );
      return;
    }
    final cash = list.any((m) => m.id == defaultCashMethodId)
        ? defaultCashMethodId
        : list.first.id;
    emit(
      state.copyWith(
        status: PosCheckoutStatus.ready,
        methods: list,
        cashMethodId: cash,
        payLaterAllowed: registeredCustomer || (walkIn.valueOrNull ?? false),
        entries: [PosEntryDraft(methodId: cash, text: total.toPlainString())],
      ),
    );
    _recalculate();
  }

  /// Pays everything with one method.
  void selectMethod(String methodId) {
    final total = state.total;
    if (total == null || state.status != PosCheckoutStatus.ready) {
      return;
    }
    emit(
      state.copyWith(
        entries: [
          PosEntryDraft(methodId: methodId, text: total.toPlainString()),
        ],
        clearMessage: true,
      ),
    );
    _recalculate();
  }

  /// Types an amount for the entry at [index].
  void setAmount(int index, String text) {
    if (state.status != PosCheckoutStatus.ready ||
        index < 0 ||
        index >= state.entries.length) {
      return;
    }
    final entries = [...state.entries];
    entries[index] = entries[index].copyWith(text: text);
    emit(state.copyWith(entries: entries, clearMessage: true));
    _recalculate();
  }

  /// Fills the entry at [index] with what is still due.
  void fillRemaining(int index) {
    final total = state.total;
    final currency = _currency;
    if (total == null || currency == null || index >= state.entries.length) {
      return;
    }
    var others = total - total;
    for (var i = 0; i < state.entries.length; i++) {
      if (i != index) {
        others += currency.parse(state.entries[i].text) ?? others - others;
      }
    }
    final due = total - others;
    setAmount(index, (due.isPositive ? due : total - total).toPlainString());
  }

  /// Splits the payment: adds a row for [methodId] (a method not used yet).
  void addSplit(String methodId) {
    if (state.status != PosCheckoutStatus.ready ||
        state.entries.any((e) => e.methodId == methodId)) {
      return;
    }
    final entries = [...state.entries, PosEntryDraft(methodId: methodId)];
    emit(state.copyWith(entries: entries));
    fillRemaining(entries.length - 1);
  }

  /// Removes the payment row at [index] (the last one cannot be removed).
  void removeEntry(int index) {
    if (state.entries.length < 2 ||
        index < 0 ||
        index >= state.entries.length) {
      return;
    }
    emit(state.copyWith(entries: [...state.entries]..removeAt(index)));
    _recalculate();
  }

  /// Changes the method of the entry at [index].
  void changeMethod(int index, String methodId) {
    if (index < 0 ||
        index >= state.entries.length ||
        state.entries.any((e) => e.methodId == methodId)) {
      return;
    }
    final entries = [...state.entries];
    entries[index] = entries[index].copyWith(methodId: methodId);
    emit(state.copyWith(entries: entries));
    _recalculate();
  }

  void _recalculate() {
    final total = state.total;
    final currency = _currency;
    if (total == null || currency == null) {
      return;
    }
    final entries = <PosPaymentEntry>[];
    String? problem;
    for (final draft in state.entries) {
      final text = draft.text.trim();
      if (text.isEmpty) {
        continue;
      }
      final money = currency.parse(text);
      if (money == null) {
        problem = 'Enter a valid amount.';
        continue;
      }
      entries.add(PosPaymentEntry(methodId: draft.methodId, received: money));
    }
    final summary = PosPaymentCalculator.calculate(
      total: total,
      entries: entries,
      cashMethodId: state.cashMethodId,
      payLaterAllowed: state.payLaterAllowed,
    );
    emit(
      state.copyWith(
        summary: problem == null
            ? summary
            : PosPaymentSummary(
                total: total,
                tendered: summary.tendered,
                applied: summary.applied,
                change: summary.change,
                balanceDue: summary.balanceDue,
                planLines: summary.planLines,
                appliedByMethod: summary.appliedByMethod,
                receivedByMethod: summary.receivedByMethod,
                problem: problem,
              ),
      ),
    );
  }

  /// Posts the sale. Safe against double taps and repeated callbacks.
  Future<void> complete({
    required List<SalesLineInput> lines,
    String? customerId,
    CreditOverrideRequest? override,
  }) async {
    // Both guards run before the first await: the second tap of a double tap
    // arrives here while the first is still waiting for the database.
    if (_inFlight || state.status != PosCheckoutStatus.ready) {
      return;
    }
    final summary = state.summary;
    if (summary == null || !summary.isValid) {
      emit(
        state.copyWith(
          message: summary?.problem ?? 'Check the payment amounts.',
        ),
      );
      return;
    }
    _inFlight = true;
    emit(
      state.copyWith(
        status: PosCheckoutStatus.submitting,
        clearMessage: true,
        clearCreditFailure: true,
      ),
    );
    try {
      final result = await _post(
        lines: lines,
        plan: summary.plan,
        customerId: customerId,
        override: override,
      );
      final invoice = result.valueOrNull;
      if (invoice == null) {
        final failure = result.failureOrNull!;
        emit(
          state.copyWith(
            status: PosCheckoutStatus.ready,
            message: describeFailure(failure),
            creditFailure: failure is CreditLimitExceededFailure
                ? failure
                : null,
          ),
        );
        _inFlight = false;
        return;
      }
      // Stay "in flight" for good: this checkout has posted its sale.
      final receipt = PosSaleReceipt(
        invoice: invoice,
        payments: [
          for (final entry in summary.receivedByMethod.entries)
            ReceiptPayment(
              methodName: state.methodName(entry.key),
              received: entry.value,
            ),
        ],
        tendered: summary.tendered,
        change: summary.change,
        balanceDue: summary.balanceDue,
      );
      emit(
        state.copyWith(status: PosCheckoutStatus.completed, receipt: receipt),
      );
      // The sale is saved. Remembering it for reprints and printing are
      // extras: whatever goes wrong there must never reopen the checkout.
      try {
        await _receipts.remember(receipt);
        await _autoPrint(receipt);
      } on Object {
        // Ignored on purpose.
      }
    } on Object catch (error) {
      // The use case reports failures as results; this is the safety net.
      emit(
        state.copyWith(
          status: PosCheckoutStatus.ready,
          message: 'The sale could not be completed. Nothing was saved.',
        ),
      );
      _inFlight = false;
      assert(() {
        // ignore: avoid_print
        print('PosCheckoutCubit.complete: $error');
        return true;
      }());
    }
  }

  Future<void> _autoPrint(PosSaleReceipt receipt) async {
    final pos = await _posSettings.load();
    final settings = pos.valueOrNull;
    if (settings != null && settings.autoPrint && settings.printer.isDirect) {
      await printReceipt();
    }
  }

  /// The receipt of the completed sale laid out with the current settings
  /// (for the preview), or `null` when there is no sale or it cannot be laid
  /// out.
  Future<ReceiptDocument?> receiptDocument() async {
    final receipt = state.receipt;
    if (receipt == null) {
      return null;
    }
    return (await _receipts.compose(receipt)).valueOrNull;
  }

  /// Prints the receipt of the completed sale.
  Future<void> printReceipt() async {
    final receipt = state.receipt;
    if (receipt == null || _printing) {
      return;
    }
    _printing = true;
    emit(
      state.copyWith(
        printStatus: PosPrintStatus.printing,
        clearPrintMessage: true,
      ),
    );
    final result = await _receipts.print(receipt);
    _printing = false;
    if (isClosed) {
      return;
    }
    final failure = result.failureOrNull;
    emit(
      failure == null
          ? state.copyWith(
              printStatus: PosPrintStatus.printed,
              printMessage: 'Receipt sent to the printer.',
            )
          : state.copyWith(
              printStatus: PosPrintStatus.failed,
              printMessage: failure.userMessage,
            ),
    );
  }

  /// Shares the receipt of the completed sale as a PDF.
  Future<void> shareReceipt() async {
    final receipt = state.receipt;
    if (receipt == null || _printing) {
      return;
    }
    _printing = true;
    final result = await _receipts.share(receipt);
    _printing = false;
    final failure = result.failureOrNull;
    if (failure != null && !isClosed) {
      emit(
        state.copyWith(
          printStatus: PosPrintStatus.failed,
          printMessage: failure.userMessage,
        ),
      );
    }
  }

  /// A message for [failure] that names the actual problem (for example the
  /// product that is out of stock) instead of "please correct the fields".
  static String describeFailure(Failure failure) {
    if (failure is ValidationFailure && failure.fieldErrors.isNotEmpty) {
      final messages = failure.fieldErrors.values.toSet();
      return messages.join('\n');
    }
    return failure.userMessage;
  }
}
