import 'package:flutter_test/flutter_test.dart';
import 'package:inventrix/features/data_exchange/interchange/domain/codec/value_codec.dart';
import 'package:inventrix/features/data_exchange/interchange/domain/schema/column_def.dart';

const _text = ColumnDef('t', ColumnKind.text, nullable: true);
const _money = ColumnDef('m_minor', ColumnKind.money, min: 0);
const _signed = ColumnDef('s_minor', ColumnKind.money);
const _qty = ColumnDef('q_milli', ColumnKind.quantity);
const _pct = ColumnDef('r_bp', ColumnKind.percent, min: 0, max: 100000);
const _int = ColumnDef('i', ColumnKind.integer, nullable: true);
const _bool = ColumnDef('b', ColumnKind.boolean, nullable: true);
const _date = ColumnDef('d', ColumnKind.date, nullable: true);
const _ts = ColumnDef('ts', ColumnKind.timestamp, nullable: true);

Object? rt(ColumnDef c, Object? v, {int scale = 2}) {
  final cell = ValueCodec.encode(c, v, moneyScale: scale);
  final back = ValueCodec.decode(c, cell.text, moneyScale: scale);
  if (!back.isOk)
    throw StateError('decode failed: ${back.error} for "${cell.text}"');
  return back.value;
}

void main() {
  group('money', () {
    test('keeps trailing zeros and exact digits', () {
      expect(ValueCodec.encode(_money, 12550).text, equals('125.50'));
      expect(ValueCodec.encode(_money, 500).text, equals('5.00'));
      expect(ValueCodec.encode(_money, 0).text, equals('0.00'));
      expect(ValueCodec.encode(_money, 1).text, equals('0.01'));
      expect(ValueCodec.encode(_money, 100000).text, equals('1000.00'));
      expect(ValueCodec.encode(_signed, -5).text, equals('-0.05'));
    });
    test('honours the row scale (0, 3, 4 decimals)', () {
      expect(
        ValueCodec.encode(_money, 1234, moneyScale: 0).text,
        equals('1234'),
      );
      expect(
        ValueCodec.encode(_money, 1234, moneyScale: 3).text,
        equals('1.234'),
      );
      expect(
        ValueCodec.encode(_money, 5, moneyScale: 4).text,
        equals('0.0005'),
      );
    });
    test('round trips every value without drift', () {
      for (final v in [
        0,
        1,
        9,
        10,
        99,
        100,
        101,
        12345678901,
        999999999999999,
      ]) {
        expect(rt(_money, v), equals(v));
      }
      expect(rt(_signed, -123456), equals(-123456));
    });
    test('rejects more decimals than the scale and never rounds', () {
      expect(ValueCodec.decode(_money, '1.005').isOk, isFalse);
      expect(ValueCodec.decode(_money, '1.500').value, equals(150));
      expect(ValueCodec.decode(_money, '1,50').isOk, isFalse);
      expect(
        ValueCodec.decode(_money, 'abc').error,
        equals('Expected a valid decimal number.'),
      );
      expect(ValueCodec.decode(_money, '-1').isOk, isFalse); // min 0
    });
    test('numbers are flagged numeric, text is not', () {
      expect(ValueCodec.encode(_money, 5).numeric, isTrue);
      expect(ValueCodec.encode(_text, 'x').numeric, isFalse);
    });
  });

  group('quantity and percent', () {
    test('quantity has 3 places', () {
      expect(ValueCodec.encode(_qty, 2500).text, equals('2.500'));
      expect(rt(_qty, 1), equals(1));
      expect(ValueCodec.decode(_qty, '1.2345').isOk, isFalse);
    });
    test('percent is basis points / 100 with 2 places', () {
      expect(ValueCodec.encode(_pct, 1800).text, equals('18.00'));
      expect(ValueCodec.encode(_pct, 925).text, equals('9.25'));
      expect(rt(_pct, 100000), equals(100000));
      expect(ValueCodec.decode(_pct, '1000.01').isOk, isFalse);
    });
  });

  group('null, empty and text', () {
    test('NULL, empty string and [empty] stay distinct', () {
      expect(ValueCodec.encode(_text, null).text, equals(''));
      expect(ValueCodec.encode(_text, '').text, equals('[empty]'));
      expect(rt(_text, null), isNull);
      expect(rt(_text, ''), equals(''));
      expect(rt(_text, '[empty]'), equals('[empty]'));
    });
    test('zero is never null and null is never zero', () {
      expect(rt(_int, 0), equals(0));
      expect(rt(_int, null), isNull);
      expect(ValueCodec.decode(_money, '').isOk, isFalse); // required
    });
    test('formula-looking text is guarded and restored', () {
      for (final s in [
        '=SUM(A1)',
        '+1',
        '-5',
        '@x',
        '\tx',
        "'abc",
        r'\path',
        "'=x",
        r"\'=x",
        'normal',
        '0012',
        '1E5',
        ' lead',
      ]) {
        final cell = ValueCodec.encodeText(s);
        expect(ValueCodec.decodeText(cell), equals(s));
        if ('=+-@\t'.contains(s[0])) {
          expect(cell.startsWith("'"), isTrue);
        }
      }
    });
    test('identifiers keep leading zeros and are text cells', () {
      final c = ValueCodec.encode(_text, '0012345');
      expect(c.numeric, isFalse);
      expect(c.text, equals('0012345'));
    });
  });

  group('booleans', () {
    test('true/false/1/0, nothing else', () {
      expect(rt(_bool, 1), isTrue);
      expect(rt(_bool, 0), isFalse);
      expect(ValueCodec.decode(_bool, 'maybe').isOk, isFalse);
      expect(ValueCodec.decode(_bool, 'TRUE').value, isTrue);
    });
  });

  group('dates', () {
    test('midnight writes a plain date, otherwise a timestamp', () {
      final d = DateTime.utc(2026, 4, 1).millisecondsSinceEpoch;
      expect(ValueCodec.encode(_date, d).text, equals('2026-04-01'));
      expect(rt(_date, d), equals(d));
      final odd = d + 3600000;
      expect(
        ValueCodec.encode(_date, odd).text,
        equals('2026-04-01T01:00:00.000Z'),
      );
      expect(rt(_date, odd), equals(odd));
    });
    test('timestamps keep milliseconds and are UTC', () {
      final t = DateTime.utc(2026, 12, 9, 10, 20, 30, 7).millisecondsSinceEpoch;
      expect(
        ValueCodec.encode(_ts, t).text,
        equals('2026-12-09T10:20:30.007Z'),
      );
      expect(rt(_ts, t), equals(t));
      expect(rt(_ts, 0), equals(0));
      expect(rt(_ts, -86400000), equals(-86400000));
    });
    test('invalid dates are errors', () {
      expect(ValueCodec.decode(_date, '2026-02-30').isOk, isFalse);
      expect(ValueCodec.decode(_date, '31/03/2026').isOk, isFalse);
      expect(ValueCodec.decode(_ts, '2026-13-01T00:00:00Z').isOk, isFalse);
    });
  });

  group('integers', () {
    test('plain, Excel-style .0 accepted, text rejected', () {
      expect(ValueCodec.decode(_int, '12').value, equals(12));
      expect(ValueCodec.decode(_int, '12.0').value, equals(12));
      expect(ValueCodec.decode(_int, '12.5').isOk, isFalse);
      expect(ValueCodec.decode(_int, 'x').isOk, isFalse);
    });
  });
}
