import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:inventrix/features/pos/domain/entities/pos_settings.dart';
import 'package:inventrix/features/pos/domain/printing/receipt_printing.dart';
import 'package:inventrix/features/pos/domain/repositories/pos_settings_repository.dart';
import 'package:inventrix/features/pos/domain/usecases/pos_receipt_service.dart';
import 'package:inventrix/shared/presentation/view_status.dart';

/// State of the POS settings page.
final class PosSettingsState extends Equatable {
  /// Creates a state.
  const PosSettingsState({
    this.status = ViewStatus.loading,
    this.settings = const PosSettings(),
    this.message,
    this.messageIsError = false,
    this.messageSerial = 0,
    this.devices = const [],
    this.listingDevices = false,
    this.testing = false,
  });

  /// Loading status.
  final ViewStatus status;

  /// The settings.
  final PosSettings settings;

  /// Last message for a snackbar.
  final String? message;

  /// Whether [message] is an error.
  final bool messageIsError;

  /// Makes equal messages distinct.
  final int messageSerial;

  /// Paired Bluetooth printers found.
  final List<BluetoothPrinterInfo> devices;

  /// Whether the Bluetooth list is being read.
  final bool listingDevices;

  /// Whether a test page is being sent.
  final bool testing;

  /// Copy with changes.
  PosSettingsState copyWith({
    ViewStatus? status,
    PosSettings? settings,
    String? message,
    bool messageIsError = false,
    int? messageSerial,
    List<BluetoothPrinterInfo>? devices,
    bool? listingDevices,
    bool? testing,
  }) => PosSettingsState(
    status: status ?? this.status,
    settings: settings ?? this.settings,
    message: message ?? this.message,
    messageIsError: message == null ? this.messageIsError : messageIsError,
    messageSerial: messageSerial ?? this.messageSerial,
    devices: devices ?? this.devices,
    listingDevices: listingDevices ?? this.listingDevices,
    testing: testing ?? this.testing,
  );

  @override
  List<Object?> get props => [
    status,
    settings,
    message,
    messageIsError,
    messageSerial,
    devices,
    listingDevices,
    testing,
  ];
}

/// Edits the POS settings and sets up the receipt printer.
class PosSettingsCubit extends Cubit<PosSettingsState> {
  /// Creates the cubit.
  PosSettingsCubit({
    required PosSettingsRepository repository,
    required PosReceiptService receipts,
    required BluetoothPrinterScanner scanner,
  }) : _repository = repository,
       _receipts = receipts,
       _scanner = scanner,
       super(const PosSettingsState());

  final PosSettingsRepository _repository;
  final PosReceiptService _receipts;
  final BluetoothPrinterScanner _scanner;

  /// Loads the settings.
  Future<void> load() async {
    final result = await _repository.load();
    final settings = result.valueOrNull;
    emit(
      settings == null
          ? state.copyWith(
              status: ViewStatus.failure,
              message: result.failureOrNull!.userMessage,
              messageIsError: true,
            )
          : state.copyWith(status: ViewStatus.loaded, settings: settings),
    );
  }

  /// Saves a change. The page shows the saved value, so a failed save leaves
  /// the old value on screen.
  Future<void> change(PosSettings Function(PosSettings current) edit) async {
    final result = await _repository.update(edit);
    if (isClosed) {
      return;
    }
    final saved = result.valueOrNull;
    if (saved == null) {
      _say(result.failureOrNull!.userMessage, error: true);
      return;
    }
    emit(state.copyWith(settings: saved));
  }

  /// Reads the Bluetooth printers the phone is paired with.
  Future<void> listBluetoothPrinters() async {
    emit(state.copyWith(listingDevices: true));
    final result = await _scanner.pairedPrinters();
    if (isClosed) {
      return;
    }
    final devices = result.valueOrNull;
    if (devices == null) {
      emit(state.copyWith(listingDevices: false));
      _say(result.failureOrNull!.userMessage, error: true);
      return;
    }
    emit(state.copyWith(listingDevices: false, devices: devices));
    if (devices.isEmpty) {
      _say(
        'No paired printers found. Pair the printer in the phone\'s Bluetooth '
        'settings first.',
        error: true,
      );
    }
  }

  /// Chooses a Bluetooth printer.
  Future<void> chooseBluetoothPrinter(BluetoothPrinterInfo device) => change(
    (s) => s.copyWith(
      printer: PrinterConfig(
        kind: PrinterKind.bluetooth,
        address: device.address,
        name: device.name,
      ),
    ),
  );

  /// Sends a test page to the configured printer.
  Future<void> testPrint() async {
    if (state.testing) {
      return;
    }
    emit(state.copyWith(testing: true));
    final result = await _receipts.testPrint();
    if (isClosed) {
      return;
    }
    emit(state.copyWith(testing: false));
    final failure = result.failureOrNull;
    _say(
      failure == null ? 'Test page sent to the printer.' : failure.userMessage,
      error: failure != null,
    );
  }

  void _say(String message, {required bool error}) => emit(
    state.copyWith(
      message: message,
      messageIsError: error,
      messageSerial: state.messageSerial + 1,
    ),
  );
}
