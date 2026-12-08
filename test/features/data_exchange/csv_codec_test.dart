import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:inventrix/features/data_exchange/domain/entities/tabular_data.dart';
import 'package:inventrix/features/data_exchange/domain/services/csv_codec.dart';

Uint8List bytes(String text) => Uint8List.fromList(utf8.encode(text));

void main() {
  group('CsvCodec', () {
    test('round trip keeps commas, quotes, new lines and Tamil text', () {
      const table = TabularData(
        name: 't',
        headers: ['id', 'name', 'note'],
        rows: [
          ['1', 'Apple, red', 'He said "hi"'],
          ['2', 'ஆப்பிள்', 'line1\nline2'],
          ['3', '', ''],
        ],
      );
      final back = CsvCodec.decode(
        CsvCodec.encode(table),
        name: 't',
      ).valueOrNull!;
      expect(back.headers, table.headers);
      expect(back.rows, table.rows);
    });

    test('writes a UTF-8 byte-order mark and reads it back', () {
      final out = CsvCodec.encode(
        const TabularData(
          name: 't',
          headers: ['a'],
          rows: [
            ['x'],
          ],
        ),
      );
      expect(out.sublist(0, 3), [0xEF, 0xBB, 0xBF]);
      expect(CsvCodec.decode(out, name: 't').valueOrNull!.headers, ['a']);
    });

    test('text that would run as a formula is guarded and unguarded', () {
      const table = TabularData(
        name: 't',
        headers: ['name', 'qty'],
        rows: [
          ['=SUM(A1:A9)', '-5'],
          ['+1', '2'],
          ['@cmd', '3'],
          ['-dash', '4'],
          ['plain', '5'],
        ],
        numericColumns: {1},
      );
      final raw = utf8.decode(CsvCodec.encode(table));
      expect(raw, contains("'=SUM(A1:A9)"));
      expect(raw, contains("'@cmd"));
      expect(raw, contains(',-5')); // numbers are not guarded
      final back = CsvCodec.decode(
        CsvCodec.encode(table),
        name: 't',
      ).valueOrNull!;
      expect(back.rows, table.rows);
    });

    test('a leading apostrophe that is not a guard is kept', () {
      expect(CsvCodec.unguard("'Tis"), "'Tis");
      expect(CsvCodec.unguard("'=x"), '=x');
    });

    test('semicolon and tab delimiters are detected', () {
      expect(
        CsvCodec.decode(bytes('a;b\n1;2\n'), name: 't').valueOrNull!.rows,
        [
          ['1', '2'],
        ],
      );
      expect(
        CsvCodec.decode(bytes('a\tb\n1\t2\n'), name: 't').valueOrNull!.rows,
        [
          ['1', '2'],
        ],
      );
    });

    test('blank lines are ignored, short rows are padded', () {
      final t = CsvCodec.decode(
        bytes('a,b,c\n\n1,2\n'),
        name: 't',
      ).valueOrNull!;
      expect(t.rows, [
        ['1', '2', ''],
      ]);
    });

    test('rejects binary and non UTF-8 content', () {
      expect(
        CsvCodec.decode(
          Uint8List.fromList([0x61, 0, 0x62]),
          name: 't',
        ).isFailure,
        isTrue,
      );
      expect(
        CsvCodec.decode(
          Uint8List.fromList([0x61, 0xFF, 0xFE, 0x62]),
          name: 't',
        ).isFailure,
        isTrue,
      );
    });

    test('rejects an unterminated quote and too many rows', () {
      expect(CsvCodec.decode(bytes('a\n"open'), name: 't').isFailure, isTrue);
      final many = StringBuffer('a\n');
      for (var i = 0; i < 5100; i++) {
        many.write('$i\n');
      }
      expect(CsvCodec.decode(bytes('$many'), name: 't').isFailure, isTrue);
    });

    test('an empty file has no headers', () {
      final t = CsvCodec.decode(bytes(''), name: 't').valueOrNull!;
      expect(t.headers, isEmpty);
      expect(t.rows, isEmpty);
    });
  });
}
