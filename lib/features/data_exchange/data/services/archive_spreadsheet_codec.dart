import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:inventrix/core/errors/failure.dart';
import 'package:inventrix/core/result/result.dart';
import 'package:inventrix/features/data_exchange/domain/entities/tabular_data.dart';
import 'package:inventrix/features/data_exchange/domain/services/import_limits.dart';
import 'package:inventrix/features/data_exchange/domain/services/spreadsheet_codec.dart';

/// XLSX and ZIP handling for the import / export center, without any
/// spreadsheet package.
///
/// Reading is defensive because the file is untrusted: sizes and entry counts
/// are limited, paths are checked, XML with a DOCTYPE / ENTITY declaration
/// is refused, macro workbooks are refused, formulas are never evaluated (the
/// value Excel saved is read and the user is told) and external links are
/// never followed.
final class ArchiveSpreadsheetCodec implements SpreadsheetCodec {
  /// Creates the codec; [limits] bound the size of what it reads.
  const ArchiveSpreadsheetCodec({this.limits = SheetLimits.standard});

  /// Size limits.
  final SheetLimits limits;

  @override
  bool looksLikeZip(Uint8List bytes) =>
      bytes.length >= 4 &&
      bytes[0] == 0x50 &&
      bytes[1] == 0x4B &&
      (bytes[2] == 0x03 || bytes[2] == 0x05) &&
      (bytes[3] == 0x04 || bytes[3] == 0x06);

  @override
  Result<Map<String, Uint8List>> readZip(Uint8List bytes) {
    if (bytes.length > limits.maxFileBytes) {
      return Result.failure(
        ValidationFailure(
          'The file is too large (limit ${limits.maxFileBytes ~/ (1024 * 1024)} MB).',
        ),
      );
    }
    try {
      final archive = ZipDecoder().decodeBytes(bytes, verify: true);
      if (archive.files.length > limits.maxArchiveEntries) {
        return const Result.failure(
          ValidationFailure('The archive has too many files.'),
        );
      }
      var total = 0;
      final files = <String, Uint8List>{};
      for (final file in archive.files) {
        if (!file.isFile) {
          continue;
        }
        final name = file.name;
        if (name.isEmpty ||
            name.startsWith('/') ||
            name.contains(r'\') ||
            name.contains(':') ||
            name.split('/').contains('..')) {
          return Result.failure(
            ValidationFailure('Unsafe file path in the archive: $name'),
          );
        }
        total += file.size;
        if (total > limits.maxUnzippedBytes) {
          return const Result.failure(
            ValidationFailure('The archive is too large when unpacked.'),
          );
        }
        files[name] = file.readBytes() ?? Uint8List(0);
      }
      return Result.success(files);
    } on Object catch (error, stack) {
      return Result.failure(
        ValidationFailure(
          'The file is not a valid archive.',
          cause: error,
          stackTrace: stack,
        ),
      );
    }
  }

  @override
  Uint8List writeZip(Map<String, Uint8List> files) {
    final archive = Archive();
    final names = files.keys.toList()..sort();
    for (final name in names) {
      archive.addFile(ArchiveFile.bytes(name, files[name]!));
    }
    return Uint8List.fromList(ZipEncoder().encode(archive));
  }

  // ---------------------------------------------------------------- read

  @override
  Result<List<TabularData>> readWorkbook(Uint8List bytes) {
    final zip = readZip(bytes);
    final files = zip.valueOrNull;
    if (files == null) {
      return Result.failure(zip.failureOrNull!);
    }
    if (files.keys.any((n) => n.toLowerCase().endsWith('vbaproject.bin'))) {
      return const Result.failure(
        ValidationFailure(
          'This workbook contains macros. Save it as a plain .xlsx and try '
          'again.',
        ),
      );
    }
    final workbookBytes = files['xl/workbook.xml'];
    if (workbookBytes == null || !files.containsKey('[Content_Types].xml')) {
      return const Result.failure(
        ValidationFailure('This is not an Excel (.xlsx) workbook.'),
      );
    }
    try {
      String text(String name) => utf8.decode(files[name]!);
      final workbook = utf8.decode(workbookBytes);
      for (final xml in [
        workbook,
        ...files.entries
            .where((e) => e.key.startsWith('xl/') && e.key.endsWith('.xml'))
            .map((e) => utf8.decode(e.value)),
      ]) {
        if (xml.contains('<!DOCTYPE') || xml.contains('<!ENTITY')) {
          return const Result.failure(
            ValidationFailure('The workbook contains unsafe XML.'),
          );
        }
      }
      final rels = <String, String>{};
      if (files.containsKey('xl/_rels/workbook.xml.rels')) {
        for (final m in RegExp(
          r'<Relationship\b[^>]*>',
        ).allMatches(text('xl/_rels/workbook.xml.rels'))) {
          final tag = m.group(0)!;
          final id = _attr(tag, 'Id');
          final target = _attr(tag, 'Target');
          if (id != null && target != null) {
            rels[id] = target;
          }
        }
      }
      final shared = files.containsKey('xl/sharedStrings.xml')
          ? _sharedStrings(text('xl/sharedStrings.xml'))
          : const <String>[];
      final sheets = <TabularData>[];
      for (final m in RegExp(r'<sheet\b[^>]*>').allMatches(workbook)) {
        if (sheets.length >= limits.maxSheets) {
          break;
        }
        final tag = m.group(0)!;
        final name = _unescape(_attr(tag, 'name') ?? 'Sheet');
        final rid = _attr(tag, 'r:id') ?? _attr(tag, 'id');
        var target = rid == null ? null : rels[rid];
        if (target == null) {
          continue;
        }
        target = target.startsWith('/')
            ? target.substring(1)
            : 'xl/${target.startsWith('xl/') ? target.substring(3) : target}';
        final sheetBytes = files[target];
        if (sheetBytes == null) {
          continue;
        }
        final parsed = _sheet(name, utf8.decode(sheetBytes), shared);
        final table = parsed.valueOrNull;
        if (table == null) {
          return Result.failure(parsed.failureOrNull!);
        }
        sheets.add(table);
      }
      if (sheets.isEmpty) {
        return const Result.failure(
          ValidationFailure('The workbook has no readable sheets.'),
        );
      }
      return Result.success(sheets);
    } on FormatException {
      return const Result.failure(
        ValidationFailure('The workbook contains text that is not UTF-8.'),
      );
    } on Object catch (error, stack) {
      return Result.failure(
        ValidationFailure(
          'The workbook cannot be read.',
          cause: error,
          stackTrace: stack,
        ),
      );
    }
  }

  List<String> _sharedStrings(String xml) {
    final result = <String>[];
    for (final si in RegExp(
      r'<si\b[^>]*>(.*?)</si>',
      dotAll: true,
    ).allMatches(xml)) {
      final body = si
          .group(1)!
          .replaceAll(RegExp(r'<rPh\b[^>]*>.*?</rPh>', dotAll: true), '');
      final out = StringBuffer();
      for (final t in RegExp(
        r'<t\b[^>]*>(.*?)</t>',
        dotAll: true,
      ).allMatches(body)) {
        out.write(_unescape(t.group(1)!));
      }
      result.add(out.toString());
    }
    return result;
  }

  Result<TabularData> _sheet(String name, String xml, List<String> shared) {
    final grid = <int, Map<int, String>>{};
    var maxColumn = -1;
    var formulaCells = 0;
    for (final rowMatch in RegExp(
      r'<row\b([^>]*?)(?:/>|>(.*?)</row>)',
      dotAll: true,
    ).allMatches(xml)) {
      final body = rowMatch.group(2);
      if (body == null) {
        continue;
      }
      final rowIndex = int.tryParse(_attr(rowMatch.group(1)!, 'r') ?? '');
      final r = (rowIndex ?? (grid.isEmpty ? 1 : grid.keys.last + 2)) - 1;
      if (r > limits.maxRows + 1) {
        return Result.failure(
          ValidationFailure('A sheet has more than ${limits.maxRows} rows.'),
        );
      }
      var nextColumn = 0;
      for (final c in RegExp(
        r'<c\b([^>]*?)(?:/>|>(.*?)</c>)',
        dotAll: true,
      ).allMatches(body)) {
        final attrs = c.group(1)!;
        final inner = c.group(2) ?? '';
        final ref = _attr(attrs, 'r');
        final column = ref == null ? nextColumn : _columnIndex(ref);
        nextColumn = column + 1;
        if (column >= limits.maxColumns) {
          return Result.failure(
            ValidationFailure(
              'A sheet has more than ${limits.maxColumns} columns.',
            ),
          );
        }
        if (inner.contains('<f')) {
          formulaCells++;
        }
        final type = _attr(attrs, 't');
        String value;
        if (type == 'inlineStr') {
          final out = StringBuffer();
          for (final t in RegExp(
            r'<t\b[^>]*>(.*?)</t>',
            dotAll: true,
          ).allMatches(inner)) {
            out.write(_unescape(t.group(1)!));
          }
          value = out.toString();
        } else {
          final v = RegExp(r'<v>(.*?)</v>', dotAll: true).firstMatch(inner);
          final raw = v == null ? '' : _unescape(v.group(1)!);
          switch (type) {
            case 's':
              final i = int.tryParse(raw);
              value = i != null && i >= 0 && i < shared.length ? shared[i] : '';
            case 'b':
              value = raw == '1' ? 'true' : 'false';
            case 'e':
              value = '';
            case 'str':
              value = raw;
            default:
              value = _number(raw);
          }
        }
        if (value.length > limits.maxCellLength) {
          return Result.failure(
            ValidationFailure(
              'A cell is longer than ${limits.maxCellLength} characters.',
            ),
          );
        }
        if (value.isNotEmpty) {
          grid.putIfAbsent(r, () => {})[column] = value;
          if (column > maxColumn) {
            maxColumn = column;
          }
        }
      }
    }
    final warnings = [
      if (formulaCells > 0)
        'Sheet "$name": $formulaCells cell(s) contain formulas. Formulas are '
            'never evaluated; the value saved in the file is used.',
    ];
    if (grid.isEmpty) {
      return Result.success(
        TabularData(
          name: name,
          headers: const [],
          rows: const [],
          warnings: warnings,
        ),
      );
    }
    final rowKeys = grid.keys.toList()..sort();
    final first = rowKeys.first;
    final width = maxColumn + 1;
    List<String> line(int r) => [
      for (var c = 0; c < width; c++) grid[r]?[c] ?? '',
    ];
    final headers = line(first).map((h) => h.trim()).toList();
    final rows = <List<String>>[];
    for (var r = first + 1; r <= rowKeys.last; r++) {
      rows.add(line(r));
    }
    return Result.success(
      TabularData(name: name, headers: headers, rows: rows, warnings: warnings),
    );
  }

  /// Excel stores numbers like `1.2E-2` or `100.00000000000001`; this gives
  /// a plain decimal without exponent.
  String _number(String raw) {
    if (raw.isEmpty) {
      return '';
    }
    final dot = raw.indexOf('.');
    final longFraction = dot >= 0 && raw.length - dot - 1 > 10;
    if (!raw.contains('E') && !raw.contains('e') && !longFraction) {
      return raw;
    }
    final d = double.tryParse(raw);
    if (d == null || !d.isFinite) {
      return raw;
    }
    var s = d.toStringAsFixed(10);
    if (s.contains('.')) {
      s = s.replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
    }
    return s;
  }

  static String? _attr(String tag, String name) {
    final m = RegExp('(?:^|\\s)$name="([^"]*)"').firstMatch(tag);
    return m?.group(1);
  }

  static int _columnIndex(String ref) {
    var n = 0;
    for (final unit in ref.codeUnits) {
      if (unit >= 65 && unit <= 90) {
        n = n * 26 + (unit - 64);
      } else if (unit >= 97 && unit <= 122) {
        n = n * 26 + (unit - 96);
      } else {
        break;
      }
    }
    return n - 1;
  }

  static String _unescape(String s) => s
      .replaceAllMapped(RegExp(r'&#x([0-9A-Fa-f]+);'), (m) {
        final c = int.tryParse(m.group(1)!, radix: 16);
        return c == null ? '' : String.fromCharCode(c);
      })
      .replaceAllMapped(RegExp(r'&#(\d+);'), (m) {
        final c = int.tryParse(m.group(1)!);
        return c == null ? '' : String.fromCharCode(c);
      })
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&apos;', "'")
      .replaceAll('&amp;', '&');

  // --------------------------------------------------------------- write

  @override
  Uint8List writeWorkbook(List<TabularData> sheets) {
    final names = _uniqueNames(sheets);
    final archive = Archive()
      ..addFile(_file('[Content_Types].xml', _contentTypes(sheets.length)))
      ..addFile(_file('_rels/.rels', _rootRels))
      ..addFile(_file('xl/workbook.xml', _workbook(names)))
      ..addFile(
        _file('xl/_rels/workbook.xml.rels', _workbookRels(sheets.length)),
      )
      ..addFile(_file('xl/styles.xml', _styles));
    for (var i = 0; i < sheets.length; i++) {
      archive.addFile(
        _file('xl/worksheets/sheet${i + 1}.xml', _sheetXml(sheets[i])),
      );
    }
    return Uint8List.fromList(ZipEncoder().encode(archive));
  }

  ArchiveFile _file(String name, String text) =>
      ArchiveFile.bytes(name, utf8.encode(text));

  List<String> _uniqueNames(List<TabularData> sheets) {
    final used = <String>{};
    final result = <String>[];
    for (final sheet in sheets) {
      var base = sheet.name.replaceAll(RegExp(r'[\[\]:*?/\\]'), '_').trim();
      if (base.isEmpty) {
        base = 'Sheet';
      }
      if (base.length > 31) {
        base = base.substring(0, 31);
      }
      var name = base;
      var n = 2;
      while (!used.add(name.toLowerCase())) {
        final suffix = '_$n';
        name =
            '${base.length + suffix.length > 31 ? base.substring(0, 31 - suffix.length) : base}$suffix';
        n++;
      }
      result.add(name);
    }
    return result;
  }

  static const String _header =
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n';

  String _contentTypes(int count) =>
      '$_header<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
      '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
      '<Default Extension="xml" ContentType="application/xml"/>'
      '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>'
      '<Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>'
      '${[for (var i = 1; i <= count; i++) '<Override PartName="/xl/worksheets/sheet$i.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>'].join()}'
      '</Types>';

  static const String _rootRels =
      '$_header<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
      '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>'
      '</Relationships>';

  String _workbook(List<String> names) =>
      '$_header<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" '
      'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"><sheets>'
      '${[for (var i = 0; i < names.length; i++) '<sheet name="${_escape(names[i])}" sheetId="${i + 1}" r:id="rId${i + 1}"/>'].join()}'
      '</sheets></workbook>';

  String _workbookRels(int count) =>
      '$_header<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
      '${[for (var i = 1; i <= count; i++) '<Relationship Id="rId$i" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet$i.xml"/>'].join()}'
      '<Relationship Id="rId${count + 1}" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>'
      '</Relationships>';

  static const String _styles =
      '$_header<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
      '<fonts count="2"><font><sz val="11"/><name val="Calibri"/></font>'
      '<font><b/><sz val="11"/><name val="Calibri"/></font></fonts>'
      '<fills count="2"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill></fills>'
      '<borders count="1"><border><left/><right/><top/><bottom/><diagonal/></border></borders>'
      '<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>'
      '<cellXfs count="2"><xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>'
      '<xf numFmtId="0" fontId="1" fillId="0" borderId="0" xfId="0" applyFont="1"/></cellXfs>'
      '</styleSheet>';

  static final RegExp _plainNumber = RegExp(r'^-?\d{1,15}(\.\d{1,12})?$');

  String _sheetXml(TabularData table) {
    final out = StringBuffer(
      '$_header<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><sheetData>',
    )..write(_row(1, table.headers, const {}, header: true));
    for (var i = 0; i < table.rows.length; i++) {
      out.write(_row(i + 2, table.rows[i], table.numericColumns));
    }
    out.write('</sheetData></worksheet>');
    return out.toString();
  }

  String _row(
    int number,
    List<String> cells,
    Set<int> numeric, {
    bool header = false,
  }) {
    final out = StringBuffer('<row r="$number">');
    for (var c = 0; c < cells.length; c++) {
      final value = cells[c];
      if (value.isEmpty) {
        continue;
      }
      final ref = '${_column(c)}$number';
      if (numeric.contains(c) && _plainNumber.hasMatch(value)) {
        // the exact text: no binary rounding of money
        out.write('<c r="$ref"><v>$value</v></c>');
      } else {
        out.write(
          '<c r="$ref" t="inlineStr"${header ? ' s="1"' : ''}>'
          '<is><t xml:space="preserve">${_escape(value)}</t></is></c>',
        );
      }
    }
    out.write('</row>');
    return out.toString();
  }

  static String _column(int index) {
    var n = index;
    var letters = '';
    do {
      letters = String.fromCharCode(65 + n % 26) + letters;
      n = n ~/ 26 - 1;
    } while (n >= 0);
    return letters;
  }

  static final RegExp _invalidXml = RegExp(
    r'[\x00-\x08\x0B\x0C\x0E-\x1F\uFFFE\uFFFF]',
  );

  static String _escape(String text) => text
      .replaceAll(_invalidXml, '')
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;');
}
