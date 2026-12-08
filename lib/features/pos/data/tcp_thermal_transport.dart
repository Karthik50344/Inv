import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:inventrix/core/errors/failure.dart';
import 'package:inventrix/core/result/result.dart';
import 'package:inventrix/features/pos/domain/entities/pos_settings.dart';
import 'package:inventrix/features/pos/domain/printing/receipt_printing.dart';

/// Sends ESC/POS bytes to a network printer (raw TCP, normally port 9100).
///
/// Works wherever `dart:io` sockets work (Android, iOS, desktop). Every
/// failure becomes a [ValidationFailure] with a message the cashier can act
/// on. Before printing it asks the printer for its real-time status
/// (`DLE EOT`), so "cover open", "offline" and "out of paper" are reported
/// instead of the receipt silently vanishing.
final class TcpThermalTransport implements ThermalTransport {
  /// Creates the transport.
  TcpThermalTransport({
    this.timeout = const Duration(seconds: 5),
    this.statusTimeout = const Duration(milliseconds: 800),
  });

  /// How long connecting and flushing may take.
  final Duration timeout;

  /// How long to wait for a status answer before assuming the printer does
  /// not report its state.
  final Duration statusTimeout;

  Socket? _socket;
  String? _target;
  final List<int> _received = [];

  @override
  Future<Result<void>> connect(PrinterConfig printer) async {
    final host = printer.address.trim();
    final target = '$host:${printer.port}';
    if (_socket != null && _target == target) {
      return const Result.success(null);
    }
    await disconnect();
    if (host.isEmpty) {
      return const Result.failure(
        ValidationFailure('Enter the printer address first.'),
      );
    }
    try {
      final socket = await Socket.connect(host, printer.port, timeout: timeout);
      socket.setOption(SocketOption.tcpNoDelay, true);
      // Collect what the printer sends back (status bytes) and notice when
      // it closes the connection; neither may crash the app.
      socket.listen(
        _received.addAll,
        onError: (Object _) => _forget(socket),
        onDone: () => _forget(socket),
        cancelOnError: true,
      );
      _socket = socket;
      _target = target;
      return const Result.success(null);
    } on Object {
      return Result.failure(
        ValidationFailure(
          'Could not reach the printer at $target. Check that it is on, on '
          'the same network and that the address is right.',
        ),
      );
    }
  }

  /// Sends one real-time status request and returns the answer byte, or
  /// `null` when the printer stays silent.
  Future<int?> _status(int kind) async {
    final socket = _socket;
    if (socket == null) {
      return null;
    }
    _received.clear();
    try {
      socket.add([0x10, 0x04, kind]);
      await socket.flush().timeout(timeout);
    } on Object {
      return null;
    }
    final deadline = DateTime.now().add(statusTimeout);
    while (_received.isEmpty && DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    return _received.isEmpty ? null : _received.first;
  }

  @override
  Future<Result<void>> checkReady() async {
    final printer = await _status(1);
    if (printer != null && printer & 0x08 != 0) {
      return const Result.failure(
        ValidationFailure(
          'The printer is offline. Close its cover, check the paper and '
          'make sure it is not in an error state.',
        ),
      );
    }
    if (printer == null) {
      return const Result.success(null);
    }
    final paper = await _status(4);
    if (paper != null && paper & 0x60 != 0) {
      return const Result.failure(
        ValidationFailure('The printer is out of paper.'),
      );
    }
    _received.clear();
    return const Result.success(null);
  }

  @override
  Future<Result<void>> write(Uint8List bytes) async {
    final socket = _socket;
    if (socket == null) {
      return const Result.failure(
        ValidationFailure('The printer is not connected.'),
      );
    }
    try {
      socket.add(bytes);
      await socket.flush().timeout(timeout);
      return const Result.success(null);
    } on Object {
      await disconnect();
      return const Result.failure(
        ValidationFailure('The printer stopped responding.'),
      );
    }
  }

  @override
  Future<void> disconnect() async {
    final socket = _socket;
    _socket = null;
    _target = null;
    _received.clear();
    if (socket != null) {
      try {
        await socket.close();
      } on Object {
        socket.destroy();
      }
    }
  }

  void _forget(Socket socket) {
    if (identical(_socket, socket)) {
      _socket = null;
      _target = null;
    }
  }
}
