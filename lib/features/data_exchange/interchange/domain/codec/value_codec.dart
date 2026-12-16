import 'package:inventrix/features/data_exchange/interchange/domain/schema/column_def.dart';

/// A cell as written to a file.
final class CellText {
  /// Creates a cell. An empty [text] is an empty cell (NULL).
  const CellText(this.text, {this.numeric = false});

  /// The text.
  final String text;

  /// Whether a workbook should store it as a number (exact text, no binary
  /// floating point) instead of a string.
  final bool numeric;
}

/// A decoded value or the reason it could not be decoded.
final class Decoded {
  const Decoded._(this.value, this.error);

  /// A good value (`null` is a valid NULL).
  const Decoded.ok(Object? value) : this._(value, null);

  /// A bad value.
  const Decoded.fail(String error) : this._(null, error);

  /// The typed value: `String`, `int`, `bool` or `null`.
  final Object? value;

  /// The problem, or `null`.
  final String? error;

  /// Whether decoding worked.
  bool get isOk => error == null;
}

/// The one place that turns stored values into file text and back.
///
/// Rules (documented in the exported metadata):
///  * money, quantities and percentages are integers in the database and
///    exact decimals in files; conversion uses integer arithmetic only;
///  * NULL is an empty cell, the empty string is `[empty]`;
///  * text that could be read as a spreadsheet formula is prefixed with `'`;
///  * dates are `yyyy-mm-dd`, moments are ISO 8601 UTC with milliseconds.
abstract final class ValueCodec {
  /// Text written for the empty string.
  static const String emptyToken = '[empty]';

  static const int _msPerDay = 86400000;
  static final RegExp _decimal = RegExp(r'^-?\d+(\.\d+)?$');
  static final RegExp _digits = RegExp(r'^-?\d+$');
  static final RegExp _day = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$');
  static final RegExp _moment = RegExp(
    r'^(\d{4})-(\d{2})-(\d{2})[T ](\d{2}):(\d{2}):(\d{2})(?:\.(\d{1,3}))?Z?$',
  );

  /// Decimal places a [kind] is written with, or `null`.
  static int? fixedScale(ColumnKind kind) => switch (kind) {
    ColumnKind.quantity => 3,
    ColumnKind.percent => 2,
    _ => null,
  };

  // ------------------------------------------------------------- encode

  /// Writes [raw] (a stored `String`, `int`, `bool` or `null`) for [column].
  /// [moneyScale] is the number of decimals of money values in this row.
  static CellText encode(ColumnDef column, Object? raw, {int moneyScale = 2}) {
    if (raw == null) {
      return const CellText('');
    }
    switch (column.kind) {
      case ColumnKind.text:
        return CellText(encodeText(raw.toString()));
      case ColumnKind.integer:
        return CellText(_asInt(raw).toString(), numeric: true);
      case ColumnKind.boolean:
        final b = raw is bool ? raw : _asInt(raw) != 0;
        return CellText(b ? 'true' : 'false');
      case ColumnKind.money:
        return CellText(minorToDecimal(_asInt(raw), moneyScale), numeric: true);
      case ColumnKind.quantity:
        return CellText(minorToDecimal(_asInt(raw), 3), numeric: true);
      case ColumnKind.percent:
        return CellText(minorToDecimal(_asInt(raw), 2), numeric: true);
      case ColumnKind.date:
        final ms = _asInt(raw);
        return CellText(ms % _msPerDay == 0 ? _dayText(ms) : _momentText(ms));
      case ColumnKind.timestamp:
        return CellText(_momentText(_asInt(raw)));
    }
  }

  static int _asInt(Object raw) => raw is int
      ? raw
      : raw is bool
      ? (raw ? 1 : 0)
      : raw is num
      ? raw.toInt()
      : int.parse(raw.toString());

  /// Integer minor units as an exact decimal with [scale] places.
  static String minorToDecimal(int minor, int scale) {
    final neg = minor < 0;
    final digits = (neg ? -minor : minor).toString();
    if (scale == 0) {
      return '${neg ? '-' : ''}$digits';
    }
    final padded = digits.padLeft(scale + 1, '0');
    final cut = padded.length - scale;
    return '${neg ? '-' : ''}${padded.substring(0, cut)}.'
        '${padded.substring(cut)}';
  }

  /// Writes text so that it reads back identically and cannot start a
  /// spreadsheet formula.
  static String encodeText(String s) {
    var out = s;
    if (out.isEmpty) {
      out = emptyToken;
    } else if (out == emptyToken || out.startsWith(r'\')) {
      out = '\\$out';
    }
    if (out.isNotEmpty && "=+-@\t\r'".contains(out[0])) {
      out = "'$out";
    }
    return out;
  }

  /// Reverse of [encodeText].
  static String decodeText(String s) {
    var out = s;
    if (out.startsWith("'")) {
      out = out.substring(1);
    }
    if (out == emptyToken) {
      return '';
    }
    if (out.startsWith(r'\')) {
      return out.substring(1);
    }
    return out;
  }

  static String _two(int v) => v.toString().padLeft(2, '0');

  static String _dayText(int ms) {
    final d = DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true);
    return '${d.year.toString().padLeft(4, '0')}-${_two(d.month)}-'
        '${_two(d.day)}';
  }

  static String _momentText(int ms) {
    final d = DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true);
    return '${d.year.toString().padLeft(4, '0')}-${_two(d.month)}-'
        '${_two(d.day)}T${_two(d.hour)}:${_two(d.minute)}:${_two(d.second)}.'
        '${d.millisecond.toString().padLeft(3, '0')}Z';
  }

  // ------------------------------------------------------------- decode

  /// Reads the cell [text] for [column]. An empty cell is NULL; it is an
  /// error when the column is not nullable.
  static Decoded decode(ColumnDef column, String text, {int moneyScale = 2}) {
    if (text.isEmpty) {
      return column.nullable
          ? const Decoded.ok(null)
          : const Decoded.fail('A value is required.');
    }
    switch (column.kind) {
      case ColumnKind.text:
        final value = decodeText(text);
        final allowed = column.allowed;
        if (allowed != null && !allowed.contains(value)) {
          return Decoded.fail(
            'Must be one of: ${(allowed.toList()..sort()).join(', ')}.',
          );
        }
        return Decoded.ok(value);
      case ColumnKind.integer:
        return _range(column, _wholeNumber(text));
      case ColumnKind.boolean:
        return switch (text.trim().toLowerCase()) {
          'true' || '1' => const Decoded.ok(true),
          'false' || '0' => const Decoded.ok(false),
          _ => const Decoded.fail('Expected true or false.'),
        };
      case ColumnKind.money:
        return _range(column, decimalToMinor(text, moneyScale));
      case ColumnKind.quantity:
        return _range(column, decimalToMinor(text, 3));
      case ColumnKind.percent:
        return _range(column, decimalToMinor(text, 2));
      case ColumnKind.date:
        return _date(text.trim());
      case ColumnKind.timestamp:
        return _timestamp(text.trim());
    }
  }

  static Decoded _wholeNumber(String text) {
    final t = text.trim();
    final plain = _digits.hasMatch(t)
        ? t
        : RegExp(r'^-?\d+\.0+$').hasMatch(t)
        ? t.substring(0, t.indexOf('.'))
        : null;
    if (plain == null || plain.length > 18) {
      return const Decoded.fail('Expected a whole number.');
    }
    return Decoded.ok(int.parse(plain));
  }

  static Decoded _range(ColumnDef c, Decoded d) {
    final v = d.value;
    if (!d.isOk || v is! int) {
      return d;
    }
    if (c.min != null && v < c.min!) {
      return Decoded.fail('Must be at least ${c.min}.');
    }
    if (c.max != null && v > c.max!) {
      return Decoded.fail('Must be at most ${c.max}.');
    }
    return d;
  }

  /// An exact decimal [text] as integer minor units with [scale] places.
  /// More decimals than [scale] is an error: nothing is ever rounded.
  static Decoded decimalToMinor(String text, int scale) {
    final t = text.trim();
    if (!_decimal.hasMatch(t)) {
      return const Decoded.fail('Expected a valid decimal number.');
    }
    final neg = t.startsWith('-');
    final body = neg ? t.substring(1) : t;
    final dot = body.indexOf('.');
    final whole = dot < 0 ? body : body.substring(0, dot);
    var frac = dot < 0 ? '' : body.substring(dot + 1);
    if (frac.length > scale) {
      if (RegExp(r'^0+$').hasMatch(frac.substring(scale))) {
        frac = frac.substring(0, scale);
      } else {
        return Decoded.fail(
          'Too many decimal places: at most $scale are allowed.',
        );
      }
    }
    frac = frac.padRight(scale, '0');
    final digits = '$whole$frac'.replaceFirst(RegExp(r'^0+(?=\d)'), '');
    if (digits.length > 18) {
      return const Decoded.fail('The number is too large.');
    }
    final value = int.parse(digits);
    return Decoded.ok(neg ? -value : value);
  }

  static Decoded _date(String t) {
    final d = _day.firstMatch(t);
    if (d != null) {
      final y = int.parse(d.group(1)!);
      final m = int.parse(d.group(2)!);
      final dd = int.parse(d.group(3)!);
      final date = DateTime.utc(y, m, dd);
      if (m < 1 || m > 12 || date.month != m || date.day != dd) {
        return const Decoded.fail('Not a real calendar date.');
      }
      return Decoded.ok(date.millisecondsSinceEpoch);
    }
    final ts = _timestamp(t);
    return ts.isOk ? ts : const Decoded.fail('Expected a date as yyyy-mm-dd.');
  }

  static Decoded _timestamp(String t) {
    final m = _moment.firstMatch(t);
    if (m == null) {
      return const Decoded.fail(
        'Expected a timestamp such as 2026-12-09T10:20:30.123Z.',
      );
    }
    final y = int.parse(m.group(1)!);
    final mo = int.parse(m.group(2)!);
    final d = int.parse(m.group(3)!);
    final h = int.parse(m.group(4)!);
    final mi = int.parse(m.group(5)!);
    final s = int.parse(m.group(6)!);
    final ms = int.parse((m.group(7) ?? '0').padRight(3, '0'));
    final date = DateTime.utc(y, mo, d, h, mi, s, ms);
    if (mo < 1 ||
        mo > 12 ||
        h > 23 ||
        mi > 59 ||
        s > 59 ||
        date.month != mo ||
        date.day != d) {
      return const Decoded.fail('Not a real timestamp.');
    }
    return Decoded.ok(date.millisecondsSinceEpoch);
  }
}
