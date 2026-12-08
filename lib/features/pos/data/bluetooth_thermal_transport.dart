import 'dart:typed_data';

import 'package:inventrix/core/errors/failure.dart';
import 'package:inventrix/core/result/result.dart';
import 'package:inventrix/features/pos/domain/entities/pos_settings.dart';
import 'package:inventrix/features/pos/domain/printing/receipt_printing.dart';
import 'package:print_bluetooth_thermal/print_bluetooth_thermal.dart';

/// Sends ESC/POS bytes to a Bluetooth thermal printer that is paired in the
/// phone's Bluetooth settings, and lists such printers.
///
/// Built on the `print_bluetooth_thermal` plugin (Bluetooth Classic / SPP on
/// Android). The plugin is the only place that knows about Bluetooth, so it
/// can be replaced without touching the rest of the printing code.
final class BluetoothThermalTransport
    implements ThermalTransport, BluetoothPrinterScanner {
  /// Creates the transport.
  BluetoothThermalTransport();

  static const int _chunk = 1024;
  String? _connectedTo;

  @override
  Future<Result<List<BluetoothPrinterInfo>>> pairedPrinters() async {
    try {
      if (!await PrintBluetoothThermal.isPermissionBluetoothGranted) {
        return const Result.failure(
          ValidationFailure(
            'Allow Bluetooth access for this app in the phone settings, '
            'then try again.',
          ),
        );
      }
      if (!await PrintBluetoothThermal.bluetoothEnabled) {
        return const Result.failure(
          ValidationFailure('Turn Bluetooth on, then try again.'),
        );
      }
      final devices = await PrintBluetoothThermal.pairedBluetooths;
      return Result.success([
        for (final d in devices)
          BluetoothPrinterInfo(name: d.name, address: d.macAdress),
      ]);
    } on Object {
      return const Result.failure(
        ValidationFailure(
          'Bluetooth printers cannot be listed on this device.',
        ),
      );
    }
  }

  @override
  Future<Result<void>> connect(PrinterConfig printer) async {
    final address = printer.address.trim();
    try {
      if (_connectedTo == address &&
          await PrintBluetoothThermal.connectionStatus) {
        return const Result.success(null);
      }
      _connectedTo = null;
      if (!await PrintBluetoothThermal.bluetoothEnabled) {
        return const Result.failure(
          ValidationFailure('Turn Bluetooth on, then try again.'),
        );
      }
      final connected = await PrintBluetoothThermal.connect(
        macPrinterAddress: address,
      );
      if (!connected) {
        return Result.failure(
          ValidationFailure(
            'Could not connect to ${printer.displayName}. Check that it is '
            'on, in range and paired with this phone.',
          ),
        );
      }
      _connectedTo = address;
      return const Result.success(null);
    } on Object {
      return Result.failure(
        ValidationFailure('Could not connect to ${printer.displayName}.'),
      );
    }
  }

  /// The Bluetooth plugin cannot read the printer's status, so there is
  /// nothing to check here.
  @override
  Future<Result<void>> checkReady() async => const Result.success(null);

  @override
  Future<Result<void>> write(Uint8List bytes) async {
    try {
      for (var i = 0; i < bytes.length; i += _chunk) {
        final end = i + _chunk > bytes.length ? bytes.length : i + _chunk;
        final ok = await PrintBluetoothThermal.writeBytes(
          bytes.sublist(i, end).toList(),
        );
        if (!ok) {
          _connectedTo = null;
          return const Result.failure(
            ValidationFailure('The printer did not accept the receipt.'),
          );
        }
      }
      return const Result.success(null);
    } on Object {
      _connectedTo = null;
      return const Result.failure(
        ValidationFailure('The connection to the printer was lost.'),
      );
    }
  }

  @override
  Future<void> disconnect() async {
    _connectedTo = null;
    try {
      await PrintBluetoothThermal.disconnect;
    } on Object {
      // Already disconnected.
    }
  }
}
