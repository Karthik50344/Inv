import 'dart:math' as math;
import 'dart:typed_data';

import 'package:inventrix/core/errors/failure.dart';
import 'package:inventrix/core/result/result.dart';
import 'package:inventrix/features/sales/domain/services/invoice_layout.dart';
import 'package:inventrix/features/sales/domain/services/invoice_pdf.dart';
import 'package:inventrix/shared/domain/value_objects/invoice_template.dart';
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
            ...switch (layout.template) {
              InvoiceTemplate.standard => [
                _header(layout, logoImage),
                pw.SizedBox(height: 14),
                _meta(layout),
                pw.SizedBox(height: 12),
                _items(layout),
                pw.SizedBox(height: 12),
                _summary(layout),
                ..._footerText(layout),
              ],
              InvoiceTemplate.classicTax => _classic(layout, logoImage),
              InvoiceTemplate.modernBlue => _modern(layout, logoImage),
            },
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
    PdfColor? color,
  }) => pw.Container(
    alignment: right ? pw.Alignment.topRight : pw.Alignment.topLeft,
    padding: const pw.EdgeInsets.symmetric(horizontal: 3, vertical: 3),
    child: pw.Text(
      text,
      textAlign: right ? pw.TextAlign.right : pw.TextAlign.left,
      style: pw.TextStyle(
        fontSize: size,
        color: color,
        fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
      ),
    ),
  );

  pw.Widget _items(
    InvoiceLayout layout, {
    PdfColor? head,
    PdfColor? headText,
    bool grid = false,
  }) {
    final specs = layout.columnSpecs;
    final side = pw.BorderSide(color: PdfColors.black, width: 0.5);
    final border = pw.TableBorder(
      left: grid ? side : pw.BorderSide.none,
      right: grid ? side : pw.BorderSide.none,
      verticalInside: grid ? side : pw.BorderSide.none,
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
          decoration: pw.BoxDecoration(color: head ?? _head),
          children: [
            for (final s in specs)
              _cell(s.label, right: s.alignRight, bold: true, color: headText),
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

  static const PdfColor _blue = PdfColor.fromInt(0xff0f4c81);
  static const PdfColor _tint = PdfColor.fromInt(0xffeef6fd);

  pw.Widget _text(
    String value, {
    double size = _body,
    bool bold = false,
    PdfColor? color,
  }) => pw.Text(
    value,
    style: pw.TextStyle(
      fontSize: size,
      color: color,
      fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
    ),
  );

  /// Side-by-side cells that share one height, with dividers.
  pw.Widget _boxed(
    List<pw.Widget> cells, {
    PdfColor color = PdfColors.black,
    List<double>? flex,
  }) => pw.Table(
    border: pw.TableBorder.all(color: color, width: 0.5),
    columnWidths: {
      for (var i = 0; i < cells.length; i++)
        i: pw.FlexColumnWidth(flex?[i] ?? 1),
    },
    children: [
      pw.TableRow(
        children: [
          for (final cell in cells)
            pw.Padding(padding: const pw.EdgeInsets.all(6), child: cell),
        ],
      ),
    ],
  );

  pw.Widget _block(String heading, List<pw.Widget> children) => pw.Column(
    crossAxisAlignment: pw.CrossAxisAlignment.start,
    children: [
      _text(heading, bold: true),
      pw.SizedBox(height: 3),
      ...children,
    ],
  );

  List<pw.Widget> _footerText(InvoiceLayout layout) => [
    if (layout.bankDetails.isNotEmpty) ...[
      pw.SizedBox(height: 10),
      _block('Bank details', [_text(layout.bankDetails)]),
    ],
    if (layout.terms.isNotEmpty) ...[
      pw.SizedBox(height: 10),
      _block('Terms & conditions', [_text(layout.terms)]),
    ],
  ];

  pw.Widget _signature(String label) => pw.Column(
    children: [
      pw.SizedBox(height: 32),
      pw.Container(width: 140, height: 0.5, color: PdfColors.black),
      pw.SizedBox(height: 3),
      _text(label, bold: true),
    ],
  );

  List<InvoiceField> _party(InvoiceLayout layout) => [
    for (final f in layout.meta)
      if (!_invoiceFields.contains(f.label)) f,
  ];

  List<InvoiceField> _details(InvoiceLayout layout) => [
    for (final f in layout.meta)
      if (_invoiceFields.contains(f.label)) f,
  ];

  List<pw.Widget> _classic(InvoiceLayout layout, pw.MemoryImage? logo) => [
    _boxed([pw.Center(child: _text(layout.title, size: 12, bold: true))]),
    _boxed([
      pw.Row(
        children: [
          if (logo != null) pw.Image(logo, width: 52, height: 52),
          pw.Expanded(
            child: pw.Column(
              children: [
                _text(layout.businessName, size: 17, bold: true),
                for (final line in layout.businessLines) _text(line),
              ],
            ),
          ),
          if (logo != null) pw.SizedBox(width: 52),
        ],
      ),
    ]),
    _boxed([_fields(_party(layout)), _fields(_details(layout))]),
    _items(layout, grid: true),
    _boxed([
      pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.end,
        children: [_totals(layout)],
      ),
    ]),
    _boxed([
      _block('Amount chargeable (in words)', [_text(layout.totalInWords)]),
    ]),
    if (layout.taxTable != null)
      _boxed(
        [
          _taxTable(layout.taxTable!),
          _block('Tax amount (in words)', [_text(layout.taxInWords)]),
        ],
        flex: [2, 1],
      ),
    for (final note in layout.taxNotes) _text(note),
    if (layout.bankDetails.isNotEmpty)
      _boxed([
        _block('Bank details', [_text(layout.bankDetails)]),
      ]),
    _boxed([
      _block('Declaration', [
        _text(
          'We declare that this invoice shows the actual price of the goods '
          'described and that all particulars are true and correct.',
        ),
      ]),
      pw.Column(
        children: [
          _text('for ${layout.businessName}', bold: true),
          _signature('Authorised Signatory'),
        ],
      ),
    ], flex: [2, 1]),
    if (layout.terms.isNotEmpty)
      _boxed([
        _block('Terms & conditions', [_text(layout.terms)]),
      ]),
    pw.Center(child: _text('This is a computer generated invoice', size: 7)),
  ];

  List<pw.Widget> _modern(InvoiceLayout layout, pw.MemoryImage? logo) => [
    pw.Container(height: 3, color: _blue),
    pw.SizedBox(height: 8),
    _boxed(
      [
        if (logo == null)
          _text(layout.title, size: 11, bold: true, color: _blue)
        else
          pw.Center(child: pw.Image(logo, width: 56, height: 56)),
        pw.Column(
          children: [
            _text(layout.businessName, size: 20, bold: true, color: _blue),
            for (final line in layout.businessLines) _text(line),
          ],
        ),
        pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            _text(layout.title, bold: true, color: _blue),
            pw.SizedBox(height: 4),
            _text(layout.invoiceNumber, bold: true),
          ],
        ),
      ],
      color: PdfColors.blue100,
      flex: [1, 4, 1.6],
    ),
    pw.SizedBox(height: 8),
    _boxed([
      _block('BILL TO', [_fields(_party(layout))]),
      _block('INVOICE DETAILS', [_fields(_details(layout))]),
      if (layout.bankDetails.isNotEmpty)
        _block('BANK DETAILS', [_text(layout.bankDetails)]),
    ], color: PdfColors.blue100),
    pw.SizedBox(height: 8),
    _items(layout, head: _blue, headText: PdfColors.white),
    pw.SizedBox(height: 10),
    if (layout.taxTable != null) ...[
      _text('TAX BREAKUP', bold: true, color: _blue),
      pw.SizedBox(height: 3),
      _taxTable(layout.taxTable!),
    ],
    for (final note in layout.taxNotes) _text(note),
    pw.SizedBox(height: 10),
    pw.Row(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Expanded(
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              if (layout.terms.isNotEmpty)
                _block('TERMS & CONDITIONS', [_text(layout.terms)]),
              pw.SizedBox(height: 10),
              _text('For ${layout.businessName}', bold: true),
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceAround,
                children: [
                  _signature('Authorised Signatory'),
                  _signature('Customer Signature'),
                ],
              ),
            ],
          ),
        ),
        pw.SizedBox(width: 14),
        pw.Container(
          padding: const pw.EdgeInsets.all(8),
          color: _tint,
          child: _totals(layout),
        ),
      ],
    ),
    pw.SizedBox(height: 8),
    _text('Thank you for your business!', bold: true, color: _blue),
  ];
}
