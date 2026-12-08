import 'dart:math' as math;
import 'dart:typed_data';

import 'package:inventrix/core/errors/failure.dart';
import 'package:inventrix/core/result/result.dart';
import 'package:inventrix/features/sales/domain/services/invoice_layout.dart';
import 'package:inventrix/features/sales/domain/services/invoice_pdf.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

/// Draws an [InvoiceLayout] as an A4 PDF with as many pages as the items
/// need (1 or 100+ products).
///
/// Pagination is automatic (`pw.MultiPage`):
/// * the item table header is repeated on every page (`TableRow.repeat`) and
///   a row is never split across two pages;
/// * pages after the first get a compact running header with the invoice
///   number, and every page has a footer "Page n of m";
/// * the tax summary, totals and payment summary come after the last item
///   and are kept together as one block;
/// * a voided invoice gets a VOID watermark on every page and its VOID note.
final class PdfInvoiceRenderer implements InvoicePdfRenderer {
  /// Creates the renderer. [compress] is switched off by tests to read the
  /// page content.
  const PdfInvoiceRenderer({this.compress = true});

  /// Whether the PDF streams are compressed.
  final bool compress;

  static const double _margin = 32;
  static const double _body = 8.5;
  static final PdfColor _line = PdfColors.grey400;
  static final PdfColor _head = PdfColors.grey200;

  @override
  Future<Result<Uint8List>> render(
    InvoiceLayout layout, {
    Uint8List? logo,
  }) async {
    try {
      final document = pw.Document(title: layout.fileName, compress: compress);
      final voided = layout.statusNote?.startsWith('VOID') ?? false;
      final logoImage = _decodeLogo(logo);
      document.addPage(
        pw.MultiPage(
          pageTheme: pw.PageTheme(
            pageFormat: PdfPageFormat.a4,
            margin: const pw.EdgeInsets.all(_margin),
            buildBackground: voided ? (_) => _watermark() : null,
          ),
          header: (context) => context.pageNumber == 1
              ? pw.SizedBox()
              : _runningHeader(layout),
          footer: (context) => _footer(layout, context),
          build: (context) => [
            _header(layout, logoImage),
            pw.SizedBox(height: 14),
            _meta(layout),
            pw.SizedBox(height: 12),
            _items(layout),
            pw.SizedBox(height: 12),
            _summary(layout),
            if (layout.statusNote != null) ...[
              pw.SizedBox(height: 10),
              pw.Text(
                layout.statusNote!,
                style: pw.TextStyle(
                  fontSize: 13,
                  fontWeight: pw.FontWeight.bold,
                  color: PdfColors.red800,
                ),
              ),
            ],
            if (layout.notes != null) ...[
              pw.SizedBox(height: 10),
              pw.Text(
                'Notes',
                style: pw.TextStyle(
                  fontWeight: pw.FontWeight.bold,
                  fontSize: _body,
                ),
              ),
              pw.Text(layout.notes!, style: const pw.TextStyle(fontSize: _body)),
            ],
          ],
        ),
      );
      return Result.success(await document.save());
    } on Object catch (error, stackTrace) {
      return Result.failure(
        UnexpectedFailure(
          'Could not create the invoice PDF.',
          cause: error,
          stackTrace: stackTrace,
        ),
      );
    }
  }

  pw.MemoryImage? _decodeLogo(Uint8List? bytes) {
    if (bytes == null || bytes.isEmpty) {
      return null;
    }
    try {
      return pw.MemoryImage(bytes);
    } on Object {
      return null;
    }
  }

  pw.Widget _watermark() => pw.FullPage(
    ignoreMargins: true,
    child: pw.Center(
      child: pw.Transform.rotate(
        angle: math.pi / 5,
        child: pw.Opacity(
          opacity: 0.12,
          child: pw.Text(
            'VOID',
            style: pw.TextStyle(
              fontSize: 140,
              fontWeight: pw.FontWeight.bold,
              color: PdfColors.red800,
            ),
          ),
        ),
      ),
    ),
  );

  pw.Widget _runningHeader(InvoiceLayout layout) => pw.Container(
    padding: const pw.EdgeInsets.only(bottom: 6),
    margin: const pw.EdgeInsets.only(bottom: 8),
    decoration: pw.BoxDecoration(
      border: pw.Border(bottom: pw.BorderSide(color: _line, width: 0.5)),
    ),
    child: pw.Row(
      mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
      children: [
        pw.Text(
          layout.businessName,
          style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold),
        ),
        pw.Text(
          '${layout.title}  ${layout.invoiceNumber} (continued)',
          style: const pw.TextStyle(fontSize: 9),
        ),
      ],
    ),
  );

  pw.Widget _footer(InvoiceLayout layout, pw.Context context) => pw.Container(
    margin: const pw.EdgeInsets.only(top: 8),
    child: pw.Row(
      mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
      children: [
        pw.Text(
          '${layout.invoiceNumber}  -  ${layout.businessName}',
          style: pw.TextStyle(fontSize: 8, color: PdfColors.grey700),
        ),
        pw.Text(
          'Page ${context.pageNumber} of ${context.pagesCount}',
          style: pw.TextStyle(fontSize: 8, color: PdfColors.grey700),
        ),
      ],
    ),
  );

  pw.Widget _header(InvoiceLayout layout, pw.MemoryImage? logo) => pw.Row(
    crossAxisAlignment: pw.CrossAxisAlignment.start,
    mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
    children: [
      if (logo != null)
        pw.Padding(
          padding: const pw.EdgeInsets.only(right: 12),
          child: pw.Image(logo, height: 56),
        ),
      pw.Expanded(
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Text(
              layout.businessName,
              style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold),
            ),
            for (final line in layout.businessLines)
              pw.Text(line, style: const pw.TextStyle(fontSize: _body)),
          ],
        ),
      ),
      pw.Text(
        layout.title,
        style: pw.TextStyle(fontSize: 17, fontWeight: pw.FontWeight.bold),
      ),
    ],
  );

  static const Set<String> _invoiceFields = {
    'Invoice no.',
    'Date',
    'Due date',
    'Reference',
  };

  pw.Widget _fields(List<InvoiceField> fields) => pw.Column(
    crossAxisAlignment: pw.CrossAxisAlignment.start,
    children: [
      for (final field in fields)
        pw.Padding(
          padding: const pw.EdgeInsets.only(bottom: 2),
          child: pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.SizedBox(
                width: 62,
                child: pw.Text(
                  field.label,
                  style: pw.TextStyle(
                    fontWeight: pw.FontWeight.bold,
                    fontSize: _body,
                  ),
                ),
              ),
              pw.Expanded(
                child: pw.Text(
                  field.value,
                  style: const pw.TextStyle(fontSize: _body),
                ),
              ),
            ],
          ),
        ),
    ],
  );

  pw.Widget _meta(InvoiceLayout layout) {
    final invoice = [
      for (final f in layout.meta)
        if (_invoiceFields.contains(f.label)) f,
    ];
    final customer = [
      for (final f in layout.meta)
        if (!_invoiceFields.contains(f.label)) f,
    ];
    return pw.Container(
      padding: const pw.EdgeInsets.all(8),
      decoration: pw.BoxDecoration(
        border: pw.Border.all(color: _line, width: 0.5),
      ),
      child: pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Expanded(child: _fields(customer)),
          pw.SizedBox(width: 16),
          pw.Expanded(child: _fields(invoice)),
        ],
      ),
    );
  }

  pw.Widget _cell(
    String text, {
    required bool right,
    bool bold = false,
    double size = 8,
  }) => pw.Container(
    alignment: right ? pw.Alignment.topRight : pw.Alignment.topLeft,
    padding: const pw.EdgeInsets.symmetric(horizontal: 3, vertical: 3),
    child: pw.Text(
      text,
      textAlign: right ? pw.TextAlign.right : pw.TextAlign.left,
      style: pw.TextStyle(
        fontSize: size,
        fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
      ),
    ),
  );

  pw.Widget _items(InvoiceLayout layout) {
    final specs = layout.columnSpecs;
    final border = pw.TableBorder(
      bottom: pw.BorderSide(color: _line, width: 0.5),
      top: pw.BorderSide(color: _line, width: 0.5),
      horizontalInside: pw.BorderSide(color: _line, width: 0.3),
    );
    return pw.Table(
      border: border,
      columnWidths: {
        for (var i = 0; i < specs.length; i++)
          i: specs[i].fixedWidth != null
              ? pw.FixedColumnWidth(specs[i].fixedWidth!)
              : pw.FlexColumnWidth(specs[i].weight),
      },
      children: [
        // `repeat: true` prints the header again at the top of every page.
        pw.TableRow(
          repeat: true,
          decoration: pw.BoxDecoration(color: _head),
          children: [
            for (final s in specs)
              _cell(s.label, right: s.alignRight, bold: true),
          ],
        ),
        for (final row in layout.rows)
          pw.TableRow(
            children: [
              for (var i = 0; i < specs.length; i++)
                _cell(row[i], right: specs[i].alignRight),
            ],
          ),
      ],
    );
  }

  pw.Widget _totals(InvoiceLayout layout) {
    pw.Widget row(String label, String value, {bool strong = false}) {
      final style = pw.TextStyle(
        fontWeight: strong ? pw.FontWeight.bold : pw.FontWeight.normal,
        fontSize: strong ? 11 : 9,
      );
      return pw.Padding(
        padding: const pw.EdgeInsets.symmetric(vertical: 1),
        child: pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [pw.Text(label, style: style), pw.Text(value, style: style)],
        ),
      );
    }

    return pw.SizedBox(
      width: 210,
      child: pw.Column(
        children: [
          for (final t in layout.totals) row(t.label, t.value),
          pw.Divider(thickness: 0.6),
          row(layout.grandTotal.label, layout.grandTotal.value, strong: true),
          if (layout.paymentLines.isNotEmpty) ...[
            pw.SizedBox(height: 6),
            for (final p in layout.paymentLines) row(p.label, p.value),
          ],
        ],
      ),
    );
  }

  pw.Widget _taxTable(InvoiceTaxTable table) {
    pw.Widget cell(String t, int col, {bool bold = false}) => _cell(
      t,
      right: col != 0,
      bold: bold,
      size: 8,
    );
    return pw.Table(
      border: pw.TableBorder(
        top: pw.BorderSide(color: _line, width: 0.5),
        bottom: pw.BorderSide(color: _line, width: 0.5),
        horizontalInside: pw.BorderSide(color: _line, width: 0.3),
      ),
      columnWidths: const {
        0: pw.FlexColumnWidth(2.2),
        1: pw.FlexColumnWidth(1.2),
        2: pw.FlexColumnWidth(2),
        3: pw.FlexColumnWidth(2),
      },
      children: [
        pw.TableRow(
          decoration: pw.BoxDecoration(color: _head),
          children: [
            for (var i = 0; i < table.headers.length; i++)
              cell(table.headers[i], i, bold: true),
          ],
        ),
        for (final r in table.rows)
          pw.TableRow(
            children: [for (var i = 0; i < r.length; i++) cell(r[i], i)],
          ),
        pw.TableRow(
          children: [
            for (var i = 0; i < table.totalRow.length; i++)
              cell(table.totalRow[i], i, bold: true),
          ],
        ),
      ],
    );
  }

  /// Tax summary, notes, totals and payment summary as ONE block: a
  /// `Container` is not split by `MultiPage`, so the block moves to the next
  /// page as a whole instead of being cut in two.
  pw.Widget _summary(InvoiceLayout layout) => pw.Container(
    child: pw.Row(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Expanded(
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              if (layout.taxTable != null) ...[
                pw.Text(
                  'Tax summary',
                  style: pw.TextStyle(
                    fontWeight: pw.FontWeight.bold,
                    fontSize: 9,
                  ),
                ),
                pw.SizedBox(height: 3),
                _taxTable(layout.taxTable!),
              ],
              for (final note in layout.taxNotes)
                pw.Padding(
                  padding: const pw.EdgeInsets.only(top: 3),
                  child: pw.Text(
                    note,
                    style: const pw.TextStyle(fontSize: 8),
                  ),
                ),
            ],
          ),
        ),
        pw.SizedBox(width: 18),
        _totals(layout),
      ],
    ),
  );
}
