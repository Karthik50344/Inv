import 'dart:typed_data';

import 'package:inventrix/features/pos/domain/receipt/receipt_document.dart';
import 'package:inventrix/features/pos/domain/receipt/receipt_text.dart';

/// Turns a [ReceiptDocument] into ESC/POS commands, the language of almost
/// every thermal receipt printer (Epson-compatible).
///
/// Text mode only: the printer prints its built-in font, so the text is
/// ASCII (see `ReceiptText.ascii`). Characters of other scripts print as `?`.
final class EscPosEncoder {
  /// Creates the encoder.
  const EscPosEncoder();

  static const int _esc = 0x1B;
  static const int _gs = 0x1D;
  static const int _lf = 0x0A;

  /// The bytes for [document]. [cut] ends with a partial paper cut (printers
  /// without a cutter ignore it); [feedLines] blank lines are fed first so
  /// the last line clears the tear bar.
  Uint8List encode(
    ReceiptDocument document, {
    bool cut = true,
    int feedLines = 3,
  }) {
    final out = BytesBuilder(copy: false)
      ..add(const [_esc, 0x40]) // initialise
      ..add(const [_esc, 0x61, 0x00]); // left aligned
    var bold = false;
    var large = false;
    for (final line in document.lines) {
      if (line.bold != bold) {
        out.add([_esc, 0x45, line.bold ? 1 : 0]);
        bold = line.bold;
      }
      if (line.large != large) {
        out.add([_gs, 0x21, line.large ? 0x10 : 0x00]);
        large = line.large;
      }
      out
        ..add(ReceiptText.ascii(line.text).codeUnits)
        ..addByte(_lf);
    }
    if (bold) {
      out.add(const [_esc, 0x45, 0]);
    }
    if (large) {
      out.add(const [_gs, 0x21, 0x00]);
    }
    for (var i = 0; i < feedLines; i++) {
      out.addByte(_lf);
    }
    if (cut) {
      out.add(const [_gs, 0x56, 0x42, 0x00]);
    }
    return out.toBytes();
  }
}
