import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inventrix/features/data_exchange/data/services/archive_spreadsheet_codec.dart';
import 'package:inventrix/features/data_exchange/domain/entities/tabular_data.dart';

const codec = ArchiveSpreadsheetCodec();

Uint8List zip(Map<String, String> files) {
  final a = Archive();
  files.forEach((k, v) => a.addFile(ArchiveFile.bytes(k, utf8.encode(v))));
  return Uint8List.fromList(ZipEncoder().encode(a));
}

const _types =
    '<?xml version="1.0"?><Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"></Types>';

Map<String, String> workbook(String sheetXml, {String? shared}) => {
  '[Content_Types].xml': _types,
  'xl/workbook.xml': '<workbook xmlns:r="x"><sheets><sheet name="Data" sheetId="1" r:id="rId1"/></sheets></workbook>',
  'xl/_rels/workbook.xml.rels': '<Relationships><Relationship Id="rId1" Target="worksheets/sheet1.xml"/></Relationships>',
  'xl/worksheets/sheet1.xml': sheetXml,
  if (shared != null) 'xl/sharedStrings.xml': shared,
};

void main() {
  group('ArchiveSpreadsheetCodec', () {
    test('writes and reads a workbook; money text stays exact', () {
      const sheet = TabularData(
        name: 'Products',
        headers: ['sku', 'name', 'price'],
        rows: [
          ['00123', 'Apple & <Pear>', '100.10'],
          ['FR2', 'ஆப்பிள்', '-0.05'],
          ['FR3', '=1+1', ''],
        ],
        numericColumns: {2},
      );
      final read = codec
          .readWorkbook(codec.writeWorkbook([sheet]))
          .valueOrNull!;
      expect(read.single.name, 'Products');
      expect(read.single.headers, sheet.headers);
      expect(read.single.rows, sheet.rows);
    });

    test(
      'several sheets keep their names; duplicate names are made unique',
      () {
        final book = codec.writeWorkbook([
          const TabularData(
            name: 'A',
            headers: ['x'],
            rows: [
              ['1'],
            ],
          ),
          const TabularData(
            name: 'A',
            headers: ['y'],
            rows: [
              ['2'],
            ],
          ),
        ]);
        final read = codec.readWorkbook(book).valueOrNull!;
        expect(read.map((s) => s.name).toSet().length, 2);
        expect(read[1].headers, ['y']);
      },
    );

    test('reads shared strings, numbers, booleans and gaps', () {
      final xml = zip(
        workbook(
          '<worksheet><sheetData>'
          '<row r="1"><c r="A1" t="s"><v>0</v></c><c r="C1" t="s"><v>1</v></c></row>'
          '<row r="3"><c r="A3"><v>12.5</v></c><c r="B3" t="b"><v>1</v></c>'
          '<c r="C3"><v>1.2E+2</v></c></row>'
          '</sheetData></worksheet>',
          shared: '<sst><si><t>a</t></si><si><r><t>c</t></r><r><t>c2</t></r></si></sst>',
        ),
      );
      final t = codec.readWorkbook(xml).valueOrNull!.single;
      expect(t.headers, ['a', '', 'cc2']);
      expect(t.rows, [
        ['', '', ''],
        ['12.5', 'true', '120'],
      ]);
    });

    test(
      'formulas are never evaluated: the saved value is used and reported',
      () {
        final xml = zip(
          workbook(
            '<worksheet><sheetData><row r="1"><c r="A1" t="inlineStr"><is><t>a</t></is></c></row>'
            '<row r="2"><c r="A2"><f>SUM(1,2)</f><v>3</v></c></row></sheetData></worksheet>',
          ),
        );
        final t = codec.readWorkbook(xml).valueOrNull!.single;
        expect(t.rows.single, ['3']);
        expect(t.warnings.single, contains('formulas'));
      },
    );

    test('macro workbooks are refused', () {
      final files = workbook('<worksheet><sheetData/></worksheet>')
        ..['xl/vbaProject.bin'] = 'binary';
      expect(codec.readWorkbook(zip(files)).isFailure, isTrue);
    });

    test('XML with a DOCTYPE or entity declaration is refused', () {
      final files = workbook(
        '<!DOCTYPE x [<!ENTITY a "aaaa">]><worksheet><sheetData/></worksheet>',
      );
      expect(codec.readWorkbook(zip(files)).isFailure, isTrue);
    });

    test('a zip that is not a workbook is refused', () {
      expect(codec.readWorkbook(zip({'a.txt': 'x'})).isFailure, isTrue);
      expect(
        codec.readWorkbook(Uint8List.fromList([1, 2, 3])).isFailure,
        isTrue,
      );
    });

    test('unsafe paths in an archive are refused', () {
      expect(codec.readZip(zip({'../evil.csv': 'x'})).isFailure, isTrue);
      expect(codec.readZip(zip({'/abs.csv': 'x'})).isFailure, isTrue);
      expect(codec.readZip(zip({'ok/a.csv': 'x'})).isSuccess, isTrue);
    });

    test('looksLikeZip checks the content', () {
      expect(codec.looksLikeZip(zip({'a': 'b'})), isTrue);
      expect(
        codec.looksLikeZip(Uint8List.fromList(utf8.encode('a,b'))),
        isFalse,
      );
    });

    test('zip write then read returns the same files', () {
      final out = codec.writeZip({
        'a.csv': Uint8List.fromList([1, 2]),
        'b.csv': Uint8List.fromList([3]),
      });
      final back = codec.readZip(out).valueOrNull!;
      expect(back.keys.toSet(), {'a.csv', 'b.csv'});
      expect(back['a.csv'], [1, 2]);
    });

    test('too many columns are refused', () {
      final cells = StringBuffer('<row r="1">');
      for (var c = 0; c < 70; c++) {
        cells.write(
          '<c r="${String.fromCharCode(65 + c % 26)}${c ~/ 26 == 0 ? '' : String.fromCharCode(65 + c ~/ 26 - 1)}1" t="inlineStr"><is><t>h</t></is></c>',
        );
      }
      cells.write('</row>');
      final xml = zip(
        workbook('<worksheet><sheetData>$cells</sheetData></worksheet>'),
      );
      expect(codec.readWorkbook(xml).isFailure, isTrue);
    });
  });
}
