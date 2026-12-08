/// Text helpers for fixed-width receipts. Everything here works on printable
/// ASCII only, so one character is always one column (thermal printers print
/// their own built-in font, which has no Unicode).
abstract final class ReceiptText {
  static const Map<String, String> _replacements = {
    '₹': 'Rs.',
    '€': 'EUR',
    '£': 'GBP',
    '¥': 'JPY',
    '“': '"',
    '”': '"',
    '‘': "'",
    '’': "'",
    '–': '-',
    '—': '-',
    '×': 'x',
    '…': '...',
    '•': '*',
    '\u00A0': ' ',
    'ß': 'ss',
    'à': 'a',
    'á': 'a',
    'â': 'a',
    'ã': 'a',
    'ä': 'a',
    'å': 'a',
    'À': 'A',
    'Á': 'A',
    'Â': 'A',
    'Ã': 'A',
    'Ä': 'A',
    'Å': 'A',
    'ç': 'c',
    'Ç': 'C',
    'è': 'e',
    'é': 'e',
    'ê': 'e',
    'ë': 'e',
    'È': 'E',
    'É': 'E',
    'Ê': 'E',
    'Ë': 'E',
    'ì': 'i',
    'í': 'i',
    'î': 'i',
    'ï': 'i',
    'Ì': 'I',
    'Í': 'I',
    'Î': 'I',
    'Ï': 'I',
    'ñ': 'n',
    'Ñ': 'N',
    'ò': 'o',
    'ó': 'o',
    'ô': 'o',
    'õ': 'o',
    'ö': 'o',
    'Ò': 'O',
    'Ó': 'O',
    'Ô': 'O',
    'Õ': 'O',
    'Ö': 'O',
    'ù': 'u',
    'ú': 'u',
    'û': 'u',
    'ü': 'u',
    'Ù': 'U',
    'Ú': 'U',
    'Û': 'U',
    'Ü': 'U',
    'ý': 'y',
    'ÿ': 'y',
    'Ý': 'Y',
  };

  /// [input] as printable ASCII: known symbols and accents are written out
  /// (`₹` as `Rs.`), control characters become spaces and every other
  /// character becomes `?`.
  static String ascii(String input) {
    final out = StringBuffer();
    for (final rune in input.runes) {
      final char = String.fromCharCode(rune);
      if (rune >= 0x20 && rune <= 0x7E) {
        out.write(char);
      } else if (rune < 0x20 || rune == 0x7F) {
        out.write(' ');
      } else {
        out.write(_replacements[char] ?? '?');
      }
    }
    return out.toString();
  }

  /// [text] centred in [columns] (no trailing spaces). Longer text is cut.
  static String centered(String text, int columns) {
    final clean = text.trim();
    final cut = clean.length > columns ? clean.substring(0, columns) : clean;
    final pad = (columns - cut.length) ~/ 2;
    return '${' ' * pad}$cut';
  }

  /// [text] split into lines of at most [width] characters, breaking at
  /// spaces where possible and inside words that are longer than [width].
  static List<String> wrap(String text, int width) {
    final lines = <String>[];
    for (final paragraph in text.split('\n')) {
      var current = '';
      for (final word in paragraph.trim().split(RegExp(r'\s+'))) {
        if (word.isEmpty) {
          continue;
        }
        var rest = word;
        while (rest.length > width) {
          if (current.isNotEmpty) {
            lines.add(current);
            current = '';
          }
          lines.add(rest.substring(0, width));
          rest = rest.substring(width);
        }
        if (current.isEmpty) {
          current = rest;
        } else if (current.length + 1 + rest.length <= width) {
          current = '$current $rest';
        } else {
          lines.add(current);
          current = rest;
        }
      }
      if (current.isNotEmpty) {
        lines.add(current);
      }
    }
    return lines;
  }

  /// [left] and [right] on one line of [columns] characters, [right] flush
  /// to the edge. [left] is shortened when both do not fit, [right] never.
  static String pair(String left, String right, int columns) {
    final value = right.length >= columns ? right.substring(0, columns) : right;
    final room = columns - value.length - 1;
    var label = left;
    if (room <= 0) {
      return value;
    }
    if (label.length > room) {
      label = label.substring(0, room);
    }
    return '$label${' ' * (columns - label.length - value.length)}$value';
  }

  /// A line of [char] across [columns].
  static String rule(int columns, {String char = '-'}) => char * columns;
}
