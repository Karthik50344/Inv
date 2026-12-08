import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inventrix/features/auditor_exports/data/services/xml_xlsx_writer.dart';
import 'package:inventrix/features/auditor_exports/domain/entities/export_money.dart';
import 'package:inventrix/features/auditor_exports/domain/entities/export_table.dart';
import 'package:inventrix/features/auditor_exports/domain/services/csv_encoder.dart';
import 'package:inventrix/features/auditor_exports/domain/services/export_money_columns.dart';

String csv(ExportTable t) => utf8.decode(CsvEncoder.encode(t, withBom: false));

ExportTable table(List<String> headers, List<List<Object?>> rows) =>
    ExportTable(path: 'a/t.csv', headers: headers, rows: rows);

void main() {
  group('ExportMoney text', () {
    test('two-decimal amounts keep their decimals', () {
      expect(const ExportMoney(130000, 2).toString(), '1300.00');
      expect(const ExportMoney(12550, 2).toString(), '125.50');
      expect(const ExportMoney(75, 2).toString(), '0.75');
      expect(const ExportMoney(10000000, 2).toString(), '100000.00');
      expect(const ExportMoney(0, 2).toString(), '0.00');
    });

    test('zero-decimal currencies are not divided', () {
      expect(const ExportMoney(1300, 0).toString(), '1300');
      expect(const ExportMoney(0, 0).toString(), '0');
      expect(const ExportMoney(100000, 0).toString(), '100000');
    });

    test('three- and four-decimal currencies', () {
      expect(const ExportMoney(1300000, 3).toString(), '1300.000');
      expect(const ExportMoney(125500, 3).toString(), '125.500');
      expect(const ExportMoney(5, 3).toString(), '0.005');
      expect(const ExportMoney(13000000, 4).toString(), '1300.0000');
    });

    test('negative amounts and refunds', () {
      expect(const ExportMoney(-130000, 2).toString(), '-1300.00');
      expect(const ExportMoney(-5, 2).toString(), '-0.05');
      expect(const ExportMoney(-1300, 0).toString(), '-1300');
      expect(const ExportMoney(-1, 3).toString(), '-0.001');
    });

    test('large amounts stay exact (no floating point)', () {
      expect(
        const ExportMoney(999999999999999, 2).toString(),
        '9999999999999.99',
      );
      expect(
        const ExportMoney(9007199254740993, 2).toString(),
        '90071992547409.93',
      );
    });

    test('equality compares the amount and the precision', () {
      expect(const ExportMoney(100, 2), const ExportMoney(100, 2));
      expect(const ExportMoney(100, 2), isNot(const ExportMoney(100, 0)));
    });
  });

  group('ExportMoneyColumns', () {
    test('converts *_minor columns and renames them', () {
      final out = ExportMoneyColumns.convert(
        table(
          ['id', 'total_minor', 'currency_code', 'decimal_places'],
          [
            ['a', 130000, 'INR', 2],
          ],
        ),
        fallbackDecimals: 2,
      );
      expect(out.headers, ['id', 'total', 'currency_code', 'decimal_places']);
      expect(out.rows.single[1], const ExportMoney(130000, 2));
      expect(
        csv(out),
        'id,total,currency_code,decimal_places\r\na,1300.00,INR,2\r\n',
      );
    });

    test('each row uses its own decimal places', () {
      final out = ExportMoneyColumns.convert(
        table(
          ['total_minor', 'currency_code', 'decimal_places'],
          [
            [130000, 'INR', 2],
            [1300, 'JPY', 0],
            [1300000, 'KWD', 3],
          ],
        ),
        fallbackDecimals: 2,
      );
      expect(csv(out), contains('1300.00,INR,2'));
      expect(csv(out), contains('1300,JPY,0'));
      expect(csv(out), contains('1300.000,KWD,3'));
    });

    test('uses the configured decimals when a row has no precision', () {
      final raw = table(
        ['sku', 'selling_price_minor'],
        [
          ['A', 12550],
        ],
      );
      expect(
        csv(ExportMoneyColumns.convert(raw, fallbackDecimals: 2)),
        'sku,selling_price\r\nA,125.50\r\n',
      );
      expect(
        csv(ExportMoneyColumns.convert(raw, fallbackDecimals: 0)),
        'sku,selling_price\r\nA,12550\r\n',
      );
      expect(
        csv(ExportMoneyColumns.convert(raw, fallbackDecimals: 3)),
        'sku,selling_price\r\nA,12.550\r\n',
      );
    });

    test(
      'decimal_places without currency_code is not a currency precision',
      () {
        // For example a unit of measure: its decimals are for quantities.
        final out = ExportMoneyColumns.convert(
          table(
            ['decimal_places', 'price_minor'],
            [
              [3, 12550],
            ],
          ),
          fallbackDecimals: 2,
        );
        expect(out.rows.single[1], const ExportMoney(12550, 2));
      },
    );

    test('an invalid row precision falls back to the configured one', () {
      final out = ExportMoneyColumns.convert(
        table(
          ['total_minor', 'currency_code', 'decimal_places'],
          [
            [100, 'INR', 9],
            [100, 'INR', null],
          ],
        ),
        fallbackDecimals: 2,
      );
      expect(out.rows[0][0], const ExportMoney(100, 2));
      expect(out.rows[1][0], const ExportMoney(100, 2));
    });

    test('leaves quantities, rates, ids, text and nulls alone', () {
      final out = ExportMoneyColumns.convert(
        table(
          ['id', 'quantity_milli', 'tax_rate_bp', 'note', 'tax_minor'],
          [
            ['x', 2500, 1800, 'n', null],
          ],
        ),
        fallbackDecimals: 2,
      );
      expect(out.rows.single, ['x', 2500, 1800, 'n', null]);
      expect(out.headers[4], 'tax');
    });

    test('does not rename onto an existing column', () {
      final out = ExportMoneyColumns.convert(
        table(
          ['total', 'total_minor'],
          [
            [1, 130000],
          ],
        ),
        fallbackDecimals: 2,
      );
      expect(out.headers, ['total', 'total_minor']);
      expect(out.rows.single[1], const ExportMoney(130000, 2));
    });

    test('a table without money columns is returned unchanged', () {
      final raw = table(
        ['id'],
        [
          ['x'],
        ],
      );
      expect(
        identical(ExportMoneyColumns.convert(raw, fallbackDecimals: 2), raw),
        isTrue,
      );
    });

    test('the underlying integer is preserved exactly', () {
      final out = ExportMoneyColumns.convert(
        table(
          ['amount_minor'],
          [
            [9007199254740993],
          ],
        ),
        fallbackDecimals: 2,
      );
      expect(
        (out.rows.single.single! as ExportMoney).minorUnits,
        9007199254740993,
      );
    });
  });

  group('CSV', () {
    test('negative amounts are numbers, not guarded text', () {
      final out = csv(
        table(
          ['total'],
          [
            [const ExportMoney(-130000, 2)],
            ['-formula'],
          ],
        ),
      );
      expect(out, "total\r\n-1300.00\r\n'-formula\r\n");
    });
  });

  group('XLSX', () {
    String sheetXml(List<int> bytes) {
      final archive = ZipDecoder().decodeBytes(bytes);
      return utf8.decode(
        archive.findFile('xl/worksheets/sheet1.xml')!.content as List<int>,
      );
    }

    test('money is a numeric cell with the matching number format', () {
      final bytes = const XmlXlsxWriter().write([
        table(
          ['a', 'b', 'c'],
          [
            [
              const ExportMoney(130000, 2),
              const ExportMoney(1300, 0),
              const ExportMoney(1300000, 3),
            ],
          ],
        ),
      ]);
      final xml = sheetXml(bytes);
      expect(xml, contains('<c r="A2" s="4"><v>1300.00</v></c>'));
      expect(xml, contains('<c r="B2" s="2"><v>1300</v></c>'));
      expect(xml, contains('<c r="C2" s="5"><v>1300.000</v></c>'));
      expect(
        xml,
        isNot(contains('t="inlineStr"><is><t xml:space="preserve">1300.00')),
      );
    });

    test('negative money keeps its sign', () {
      final xml = sheetXml(
        const XmlXlsxWriter().write([
          table(
            ['a'],
            [
              [const ExportMoney(-5, 2)],
            ],
          ),
        ]),
      );
      expect(xml, contains('<v>-0.05</v>'));
    });

    test('the styles define the number formats the cells use', () {
      final archive = ZipDecoder().decodeBytes(
        const XmlXlsxWriter().write([
          table(['a'], []),
        ]),
      );
      final styles = utf8.decode(
        archive.findFile('xl/styles.xml')!.content as List<int>,
      );
      for (final code in ['0', '0.0', '0.00', '0.000', '0.0000']) {
        expect(styles, contains('formatCode="$code"'));
      }
      expect(styles, contains('<cellXfs count="7">'));
    });
  });
}
