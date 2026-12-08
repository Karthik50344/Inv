import 'dart:typed_data';

import 'package:inventrix/core/errors/failure.dart';
import 'package:inventrix/core/result/result.dart';
import 'package:inventrix/features/pos/domain/printing/receipt_printing.dart';
import 'package:pdf/pdf.dart';
import 'package:printing/printing.dart';

/// Prints through the operating system's print dialog (USB, Wi-Fi and
/// AirPrint printers, "Save as PDF", ...), using the `printing` package.
final class SystemPrintGatewayImpl implements SystemPrintGateway {
  /// Creates the gateway.
  const SystemPrintGatewayImpl();

  @override
  Future<Result<void>> printPdf(
    Uint8List pdf, {
    required String jobName,
    required int widthMm,
  }) async {
    try {
      final printed = await Printing.layoutPdf(
        name: jobName,
        format: PdfPageFormat(widthMm * PdfPageFormat.mm, double.infinity),
        onLayout: (_) async => pdf,
      );
      if (!printed) {
        return const Result.failure(
          ValidationFailure('Printing was cancelled. Nothing was printed.'),
        );
      }
      return const Result.success(null);
    } on Object {
      return const Result.failure(
        ValidationFailure('The system could not print the receipt.'),
      );
    }
  }
}
