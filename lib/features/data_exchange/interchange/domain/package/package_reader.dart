import 'dart:convert';
import 'dart:typed_data';

import 'package:inventrix/core/errors/failure.dart';
import 'package:inventrix/core/result/result.dart';
import 'package:inventrix/features/data_exchange/domain/entities/tabular_data.dart';
import 'package:inventrix/features/data_exchange/domain/services/csv_codec.dart';
import 'package:inventrix/features/data_exchange/domain/services/import_limits.dart';
import 'package:inventrix/features/data_exchange/domain/services/spreadsheet_codec.dart';
import 'package:inventrix/features/data_exchange/interchange/domain/package/manifest.dart';
import 'package:inventrix/features/data_exchange/interchange/domain/package/package_models.dart';
import 'package:inventrix/features/data_exchange/interchange/domain/schema/interchange_modules.dart';

/// The raw content of a file: manifest (when the file has one) and sheets.
final class ReadPackage {
  /// Creates the result.
  const ReadPackage({
    required this.fileName,
    required this.sheets,
    required this.warnings,
    this.manifest,
    this.moduleHint,
  });

  /// The file name.
  final String fileName;

  /// The manifest, `null` for a bare CSV file.
  final PackageManifest? manifest;

  /// The sheets / CSV files, without the metadata sheet.
  final List<RawSheet> sheets;

  /// Notes from reading (formulas ignored ...).
  final List<String> warnings;

  /// For a bare CSV file without manifest: the module whose sheet matches.
  final ModuleDef? moduleHint;
}

/// Reads XLSX workbooks, CSV ZIP packages and single CSV files. It decides
/// what a file is by its content, never by its name.
final class PackageReader {
  /// Creates the reader.
  const PackageReader({required this.codec, this.limits = SheetLimits.package});

  /// Workbook and ZIP reader.
  final SpreadsheetCodec codec;

  /// Size limits.
  final SheetLimits limits;

  /// Reads [bytes].
  Result<ReadPackage> read(String fileName, Uint8List bytes) {
    if (bytes.isEmpty) {
      return const Result.failure(ValidationFailure('The file is empty.'));
    }
    if (!codec.looksLikeZip(bytes)) {
      return _singleCsv(fileName, bytes);
    }
    final zip = codec.readZip(bytes);
    final files = zip.valueOrNull;
    if (files == null) {
      return Result.failure(zip.failureOrNull!);
    }
    if (files.containsKey('xl/workbook.xml')) {
      return _workbook(fileName, bytes);
    }
    return _csvZip(fileName, files);
  }

  Result<ReadPackage> _workbook(String fileName, Uint8List bytes) {
    final wb = codec.readWorkbook(bytes);
    final tables = wb.valueOrNull;
    if (tables == null) {
      return Result.failure(wb.failureOrNull!);
    }
    TabularData? meta;
    final sheets = <RawSheet>[];
    final warnings = <String>[];
    for (final t in tables) {
      warnings.addAll(t.warnings);
      if (t.name == PackageManifest.metaSheet) {
        meta = t;
      } else {
        sheets.add(RawSheet(name: t.name, headers: t.headers, rows: t.rows));
      }
    }
    PackageManifest? manifest;
    if (meta != null) {
      final k = meta.headers.indexOf('key');
      final v = meta.headers.indexOf('value');
      if (k >= 0 && v >= 0) {
        manifest = PackageManifest({
          for (final r in meta.rows)
            if (r[k].isNotEmpty) r[k]: r[v],
        });
      }
    }
    return Result.success(
      ReadPackage(
        fileName: fileName,
        sheets: sheets,
        warnings: warnings,
        manifest: manifest,
      ),
    );
  }

  Result<ReadPackage> _csvZip(String fileName, Map<String, Uint8List> files) {
    PackageManifest? manifest;
    final manifestBytes = files[PackageManifest.manifestFile];
    if (manifestBytes != null) {
      try {
        manifest = PackageManifest.fromJson(utf8.decode(manifestBytes));
      } on FormatException {
        manifest = null;
      }
    }
    final sheets = <RawSheet>[];
    for (final e in files.entries) {
      if (!e.key.toLowerCase().endsWith('.csv') || e.key.contains('/')) {
        continue;
      }
      final name = e.key.substring(0, e.key.length - 4);
      final t = CsvCodec.decode(e.value, name: name, limits: limits);
      final table = t.valueOrNull;
      if (table == null) {
        return Result.failure(t.failureOrNull!);
      }
      sheets.add(
        RawSheet(name: name, headers: table.headers, rows: table.rows),
      );
    }
    if (sheets.isEmpty) {
      return const Result.failure(
        ValidationFailure('The ZIP file contains no CSV files.'),
      );
    }
    return Result.success(
      ReadPackage(
        fileName: fileName,
        sheets: sheets,
        warnings: const [],
        manifest: manifest,
      ),
    );
  }

  Result<ReadPackage> _singleCsv(String fileName, Uint8List bytes) {
    final base = fileName.toLowerCase().endsWith('.csv')
        ? fileName.substring(0, fileName.length - 4)
        : fileName;
    final t = CsvCodec.decode(bytes, name: base, limits: limits);
    final table = t.valueOrNull;
    if (table == null) {
      return Result.failure(t.failureOrNull!);
    }
    // The file name is only a hint: the sheet is identified by its columns.
    final headers = {...table.headers};
    ModuleDef? hint;
    String? sheetName;
    for (final m in kInterchangeModules) {
      for (final s in m.sheets) {
        final cols = {for (final c in s.def.columns) c.header};
        if (cols.length == headers.length && cols.containsAll(headers)) {
          if (hint == null || s.sheet.toLowerCase() == base.toLowerCase()) {
            hint = m;
            sheetName = s.sheet;
          }
        }
      }
    }
    return Result.success(
      ReadPackage(
        fileName: fileName,
        sheets: [
          RawSheet(
            name: sheetName ?? base,
            headers: table.headers,
            rows: table.rows,
          ),
        ],
        warnings: [
          if (hint != null)
            'A single CSV file has no manifest; it was recognised as the '
                '"$sheetName" sheet of ${hint.label} by its columns.',
        ],
        moduleHint: hint,
      ),
    );
  }
}
