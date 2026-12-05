import 'dart:typed_data';

import 'package:inventrix/core/errors/failure.dart';
import 'package:inventrix/core/result/result.dart';
import 'package:inventrix/features/data_exchange/domain/entities/tabular_data.dart';
import 'package:inventrix/features/data_exchange/domain/services/csv_codec.dart';
import 'package:inventrix/features/data_exchange/domain/services/import_limits.dart';
import 'package:inventrix/features/data_exchange/domain/services/spreadsheet_codec.dart';

/// A file read for import: every sheet (or CSV file) as a table.
final class LoadedImportFile {
  /// Creates the result.
  const LoadedImportFile({
    required this.fileName,
    required this.kind,
    required this.sheets,
    this.templateVersions = const {},
  });

  /// The layout version of each dataset that an Inventrix template guide in
  /// this file announces (`dataset id` -> version).
  final Map<String, int> templateVersions;

  /// The original file name.
  final String fileName;

  /// `csv`, `xlsx` or `zip` (decided by the content).
  final String kind;

  /// The tables; one for a CSV, one per sheet or CSV of a workbook / ZIP.
  final List<TabularData> sheets;
}

/// Reads an import file. The kind is decided by the **content**, not the
/// extension; the extension only has to be one the user may pick.
final class LoadImportFile {
  /// Creates the use case.
  const LoadImportFile({required SpreadsheetCodec codec}) : _codec = codec;

  final SpreadsheetCodec _codec;

  static const Set<String> _extensions = {'csv', 'txt', 'xlsx', 'zip'};

  /// Reads the dataset id and layout version written by [BuildTemplate]
  /// into a guide sheet.
  static Map<String, int> _versions(List<TabularData> sheets) {
    final result = <String, int>{};
    for (final s in sheets) {
      String? dataset;
      int? version;
      for (final r in s.rows) {
        if (r.length > 4 && r[1] == 'Template dataset') {
          dataset = r[4];
        } else if (r.length > 4 && r[1] == 'Template version') {
          version = int.tryParse(r[4]);
        }
      }
      if (dataset != null && version != null) {
        result[dataset] = version;
      }
    }
    return result;
  }

  /// Loads [bytes] of the file called [fileName].
  Result<LoadedImportFile> call(String fileName, Uint8List bytes) {
    final loaded = _load(fileName, bytes);
    final file = loaded.valueOrNull;
    if (file == null) {
      return loaded;
    }
    return Result.success(
      LoadedImportFile(
        fileName: file.fileName,
        kind: file.kind,
        sheets: file.sheets,
        templateVersions: _versions(file.sheets),
      ),
    );
  }

  Result<LoadedImportFile> _load(String fileName, Uint8List bytes) {
    final dot = fileName.lastIndexOf('.');
    final extension = dot < 0 ? '' : fileName.substring(dot + 1).toLowerCase();
    if (!_extensions.contains(extension)) {
      return const Result.failure(
        ValidationFailure('Choose a .csv, .xlsx or .zip file.'),
      );
    }
    if (bytes.isEmpty) {
      return const Result.failure(ValidationFailure('The file is empty.'));
    }
    if (bytes.length > ImportLimits.maxFileBytes) {
      return const Result.failure(
        ValidationFailure('The file is too large (limit 10 MB).'),
      );
    }
    final stem = dot < 0 ? fileName : fileName.substring(0, dot);
    if (!_codec.looksLikeZip(bytes)) {
      final csv = CsvCodec.decode(bytes, name: stem);
      final table = csv.valueOrNull;
      if (table == null) {
        return Result.failure(csv.failureOrNull!);
      }
      return Result.success(
        LoadedImportFile(fileName: fileName, kind: 'csv', sheets: [table]),
      );
    }
    final zip = _codec.readZip(bytes);
    final files = zip.valueOrNull;
    if (files == null) {
      return Result.failure(zip.failureOrNull!);
    }
    if (files.containsKey('xl/workbook.xml')) {
      final book = _codec.readWorkbook(bytes);
      final sheets = book.valueOrNull;
      if (sheets == null) {
        return Result.failure(book.failureOrNull!);
      }
      return Result.success(
        LoadedImportFile(fileName: fileName, kind: 'xlsx', sheets: sheets),
      );
    }
    final tables = <TabularData>[];
    for (final entry in files.entries) {
      if (!entry.key.toLowerCase().endsWith('.csv')) {
        continue;
      }
      final base = entry.key.split('/').last;
      final name = base.substring(0, base.length - 4);
      final csv = CsvCodec.decode(entry.value, name: name);
      final table = csv.valueOrNull;
      if (table == null) {
        return Result.failure(
          ValidationFailure('${entry.key}: ${csv.failureOrNull!.message}'),
        );
      }
      tables.add(table);
    }
    if (tables.isEmpty) {
      return const Result.failure(
        ValidationFailure('The ZIP contains no CSV files.'),
      );
    }
    return Result.success(
      LoadedImportFile(fileName: fileName, kind: 'zip', sheets: tables),
    );
  }
}
