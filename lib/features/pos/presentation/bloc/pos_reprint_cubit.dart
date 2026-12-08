import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:inventrix/features/pos/domain/entities/pos_saved_receipt.dart';
import 'package:inventrix/features/pos/domain/receipt/pos_sale_receipt.dart';
import 'package:inventrix/features/pos/domain/receipt/receipt_document.dart';
import 'package:inventrix/features/pos/domain/usecases/pos_receipt_service.dart';
import 'package:inventrix/features/pos/presentation/bloc/pos_checkout_cubit.dart';
import 'package:inventrix/shared/presentation/view_status.dart';

/// State of the "recent sales" sheet.
final class PosReprintState extends Equatable {
  /// Creates a state.
  const PosReprintState({
    this.status = ViewStatus.loading,
    this.items = const [],
    this.receipt,
    this.document,
    this.printStatus = PosPrintStatus.idle,
    this.message,
    this.opening = false,
  });

  /// Loading status of the list.
  final ViewStatus status;

  /// Recent POS sales, newest first.
  final List<PosReceiptExtras> items;

  /// The sale being looked at.
  final PosSaleReceipt? receipt;

  /// Its receipt, laid out.
  final ReceiptDocument? document;

  /// Printing progress.
  final PosPrintStatus printStatus;

  /// Last message.
  final String? message;

  /// Whether a sale is being opened.
  final bool opening;

  /// Copy with changes.
  PosReprintState copyWith({
    ViewStatus? status,
    List<PosReceiptExtras>? items,
    PosSaleReceipt? receipt,
    ReceiptDocument? document,
    bool clearReceipt = false,
    PosPrintStatus? printStatus,
    String? message,
    bool clearMessage = false,
    bool? opening,
  }) => PosReprintState(
    status: status ?? this.status,
    items: items ?? this.items,
    receipt: clearReceipt ? null : (receipt ?? this.receipt),
    document: clearReceipt ? null : (document ?? this.document),
    printStatus: printStatus ?? this.printStatus,
    message: clearMessage ? null : (message ?? this.message),
    opening: opening ?? this.opening,
  );

  @override
  List<Object?> get props => [
    status,
    items,
    receipt,
    document,
    printStatus,
    message,
    opening,
  ];
}

/// Lists recent POS sales and prints or shares their receipts again.
class PosReprintCubit extends Cubit<PosReprintState> {
  /// Creates the cubit.
  PosReprintCubit(this._service) : super(const PosReprintState());

  final PosReceiptService _service;
  bool _busy = false;

  /// Loads the list.
  Future<void> load() async {
    final result = await _service.recent();
    final items = result.valueOrNull;
    emit(
      items == null
          ? state.copyWith(
              status: ViewStatus.failure,
              message: result.failureOrNull!.userMessage,
            )
          : state.copyWith(
              status: items.isEmpty ? ViewStatus.empty : ViewStatus.loaded,
              items: items,
            ),
    );
  }

  /// Opens the receipt of [invoiceId].
  Future<void> open(String invoiceId) async {
    if (state.opening) {
      return;
    }
    emit(state.copyWith(opening: true, clearMessage: true));
    final loaded = await _service.load(invoiceId);
    final receipt = loaded.valueOrNull;
    if (receipt == null) {
      emit(
        state.copyWith(
          opening: false,
          message: loaded.failureOrNull!.userMessage,
        ),
      );
      return;
    }
    final document = (await _service.compose(receipt)).valueOrNull;
    emit(
      state.copyWith(
        opening: false,
        receipt: receipt,
        document: document,
        printStatus: PosPrintStatus.idle,
      ),
    );
  }

  /// Back to the list.
  void back() => emit(state.copyWith(clearReceipt: true, clearMessage: true));

  /// Prints the opened receipt again.
  Future<void> print() async {
    final receipt = state.receipt;
    if (receipt == null || _busy) {
      return;
    }
    _busy = true;
    emit(
      state.copyWith(printStatus: PosPrintStatus.printing, clearMessage: true),
    );
    final result = await _service.print(receipt);
    _busy = false;
    final failure = result.failureOrNull;
    emit(
      failure == null
          ? state.copyWith(
              printStatus: PosPrintStatus.printed,
              message: 'Receipt sent to the printer.',
            )
          : state.copyWith(
              printStatus: PosPrintStatus.failed,
              message: failure.userMessage,
            ),
    );
  }

  /// Shares the opened receipt as a PDF.
  Future<void> share() async {
    final receipt = state.receipt;
    if (receipt == null || _busy) {
      return;
    }
    _busy = true;
    final result = await _service.share(receipt);
    _busy = false;
    final failure = result.failureOrNull;
    if (failure != null) {
      emit(
        state.copyWith(
          printStatus: PosPrintStatus.failed,
          message: failure.userMessage,
        ),
      );
    }
  }
}
