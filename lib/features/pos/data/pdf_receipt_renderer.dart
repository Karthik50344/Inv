import 'dart:typed_data';

import 'package:inventrix/core/errors/failure.dart';
import 'package:inventrix/core/result/result.dart';
import 'package:inventrix/features/pos/domain/printing/receipt_printing.dart';
import 'package:inventrix/features/pos/domain/receipt/receipt_document.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

/// Draws a [ReceiptDocument] as a one-page roll PDF (58 mm or 80 mm wide,
/// as tall as the receipt needs).
///
/// The receipt is monospaced text, so the PDF has the same columns as the
/// thermal print. The built-in Courier fonts are used (no font files to
/// bundle); the text is plain ASCII by construction.
final class PdfReceiptRenderer implements ReceiptPdfRenderer {
  /// Creates the renderer. [compress] is switched off by tests to read the
  /// page content.
  const PdfReceiptRenderer({this.compress = true});

  /// Whether the PDF streams are compressed.
  final bool compress;

  static const double _marginMm = 3;
  static const double _courierAdvance = 0.6;

  @override
  Future<Result<Uint8List>> render(ReceiptDocument document) async {
    try {
      final widthPt = document.width.paperMm * PdfPageFormat.mm;
      final margin = _marginMm * PdfPageFormat.mm;
      final usable = widthPt - 2 * margin;
      final fontSize = usable / (document.width.columns * _courierAdvance);
      final regular = pw.Font.courier();
      final bold = pw.Font.courierBold();
      final pdf = pw.Document(
        title: 'Receipt ${document.title}',
        compress: compress,
      );
      pdf.addPage(
        pw.Page(
          pageFormat: PdfPageFormat(
            widthPt,
            double.infinity,
            marginLeft: margin,
            marginRight: margin,
            marginTop: margin,
            marginBottom: margin,
          ),
          build: (context) => pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              for (final line in document.lines)
                pw.Text(
                  line.text.isEmpty ? ' ' : line.text,
                  softWrap: false,
                  style: pw.TextStyle(
                    font: line.bold ? bold : regular,
                    fontSize: line.large ? fontSize * 2 : fontSize,
                  ),
                ),
            ],
          ),
        ),
      );
      return Result.success(await pdf.save());
    } on Object catch (error, stackTrace) {
      return Result.failure(
        UnexpectedFailure(
          'Could not create the receipt PDF.',
          cause: error,
          stackTrace: stackTrace,
        ),
      );
    }
  }
}
