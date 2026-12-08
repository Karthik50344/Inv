import 'dart:typed_data';

import 'package:inventrix/core/errors/failure.dart';
import 'package:inventrix/core/result/result.dart';
import 'package:inventrix/features/pos/domain/entities/pos_settings.dart';
import 'package:inventrix/features/pos/domain/printing/receipt_printing.dart';

/// Chooses the Bluetooth or the network transport by the printer kind, so
/// the receipt service deals with one [ThermalTransport].
final class RoutingThermalTransport implements ThermalTransport {
  /// Creates the router.
  RoutingThermalTransport({
    required ThermalTransport bluetooth,
    required ThermalTransport network,
  }) : _bluetooth = bluetooth,
       _network = network;

  final ThermalTransport _bluetooth;
  final ThermalTransport _network;
  ThermalTransport? _active;

  @override
  Future<Result<void>> connect(PrinterConfig printer) async {
    final next = switch (printer.kind) {
      PrinterKind.bluetooth => _bluetooth,
      PrinterKind.network => _network,
      _ => null,
    };
    if (next == null) {
      return const Result.failure(
        ValidationFailure('This printer cannot be written to directly.'),
      );
    }
    if (_active != null && !identical(_active, next)) {
      await _active!.disconnect();
    }
    _active = next;
    return next.connect(printer);
  }

  @override
  Future<Result<void>> checkReady() async =>
      _active?.checkReady() ?? const Result.success(null);

  @override
  Future<Result<void>> write(Uint8List bytes) async {
    final active = _active;
    if (active == null) {
      return const Result.failure(
        ValidationFailure('The printer is not connected.'),
      );
    }
    return active.write(bytes);
  }

  @override
  Future<void> disconnect() async {
    final active = _active;
    _active = null;
    await active?.disconnect();
  }
}
