import 'package:equatable/equatable.dart';
import 'package:inventrix/features/pos/domain/entities/pos_settings.dart';

/// One printed line of a receipt. [text] is printable ASCII, already laid
/// out for the paper width (padded, centred), at most
/// [ReceiptDocument.columnsFor] characters.
final class ReceiptLine extends Equatable {
  /// Creates a line.
  const ReceiptLine(this.text, {this.bold = false, this.large = false});

  /// The empty line.
  static const ReceiptLine blank = ReceiptLine('');

  /// The printed text.
  final String text;

  /// Bold print.
  final bool bold;

  /// Double-width print: such a line has half the columns.
  final bool large;

  @override
  List<Object?> get props => [text, bold, large];
}

/// A receipt laid out for one [width]: plain lines that every output (the
/// ESC/POS printer, the PDF, the on-screen preview) draws the same way.
final class ReceiptDocument extends Equatable {
  /// Creates a document.
  const ReceiptDocument({
    required this.width,
    required this.lines,
    required this.title,
  });

  /// The paper width it was laid out for.
  final ReceiptWidth width;

  /// The lines, top to bottom.
  final List<ReceiptLine> lines;

  /// Short name for file names and print jobs (for example the receipt
  /// number).
  final String title;

  /// Characters per line available to [line].
  static int columnsFor(ReceiptWidth width, {bool large = false}) =>
      large ? width.columns ~/ 2 : width.columns;

  /// The receipt as text, one line per row. Used by previews and tests.
  String get plainText => lines.map((l) => l.text).join('\n');

  /// Whether every line fits the paper width.
  bool get fits =>
      lines.every((l) => l.text.length <= columnsFor(width, large: l.large));

  @override
  List<Object?> get props => [width, lines, title];
}
