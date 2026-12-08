import 'dart:typed_data';

import 'package:inventrix/core/result/result.dart';
import 'package:inventrix/features/pos/domain/entities/pos_settings.dart';
import 'package:inventrix/features/pos/domain/receipt/receipt_document.dart';

/// A byte pipe to one thermal printer (Bluetooth or TCP).
abstract interface class ThermalTransport {
  /// Opens the connection to [printer]. Does nothing if already connected
  /// to it.
  Future<Result<void>> connect(PrinterConfig printer);

  /// Asks the printer whether it can print now (paper present, cover
  /// closed, online). Succeeds when the printer reports no problem **or does
  /// not answer**: many printers cannot report their state, and silence is
  /// not a fault. Fails with a readable message for a reported problem.
  Future<Result<void>> checkReady();

  /// Writes [bytes] over the open connection.
  Future<Result<void>> write(Uint8List bytes);

  /// Closes the connection (never fails).
  Future<void> disconnect();
}

/// Opens the operating system's print dialog for a PDF.
abstract interface class SystemPrintGateway {
  /// Prints [pdf] on a roll of [widthMm]. Returns a failure when the user
  /// cancels or the system cannot print, so a receipt is never reported
  /// printed when it was not.
  Future<Result<void>> printPdf(
    Uint8List pdf, {
    required String jobName,
    required int widthMm,
  });
}

/// Draws a [ReceiptDocument] as a PDF roll receipt.
abstract interface class ReceiptPdfRenderer {
  /// The PDF bytes.
  Future<Result<Uint8List>> render(ReceiptDocument document);
}

/// A Bluetooth printer that was found (paired in the system settings).
final class BluetoothPrinterInfo {
  /// Creates the info.
  const BluetoothPrinterInfo({required this.name, required this.address});

  /// Device name.
  final String name;

  /// Bluetooth address.
  final String address;
}

/// Lists the Bluetooth printers the phone is paired with.
abstract interface class BluetoothPrinterScanner {
  /// Paired devices. Fails with a readable message when Bluetooth is off or
  /// the permission is missing.
  Future<Result<List<BluetoothPrinterInfo>>> pairedPrinters();
}
