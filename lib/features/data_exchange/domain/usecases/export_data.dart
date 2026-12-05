import 'dart:typed_data';

import 'package:inventrix/core/errors/failure.dart';
import 'package:inventrix/core/result/result.dart';
import 'package:inventrix/core/services/clock.dart';
import 'package:inventrix/core/services/id_generator.dart';
import 'package:inventrix/features/data_exchange/domain/entities/dataset_spec.dart';
import 'package:inventrix/features/data_exchange/domain/entities/export_models.dart';
import 'package:inventrix/features/data_exchange/domain/entities/history_entry.dart';
import 'package:inventrix/features/data_exchange/domain/entities/tabular_data.dart';
import 'package:inventrix/features/data_exchange/domain/repositories/data_exchange_history_repository.dart';
import 'package:inventrix/features/data_exchange/domain/services/csv_codec.dart';
import 'package:inventrix/features/data_exchange/domain/services/dataset_registry.dart';
import 'package:inventrix/features/data_exchange/domain/services/record_filter.dart';
import 'package:inventrix/features/data_exchange/domain/services/spreadsheet_codec.dart';

/// Exports selected records and columns of one or more datasets as CSV
/// (a ZIP when several datasets) or as one workbook.
///
/// Every file keeps the `id` column (the stable key for re-importing) even
/// when the user hides it, money is written with the decimals of the
/// currency, and CSV text is guarded against spreadsheet formulas.
final class ExportData {
  /// Creates the use case.
  const ExportData({
    required DatasetRegistry registry,
    required SpreadsheetCodec codec,
    required DataExchangeHistoryRepository history,
    required IdGenerator ids,
    required Clock clock,
  }) : _registry = registry,
       _codec = codec,
       _history = history,
       _ids = ids,
       _clock = clock;

  final DatasetRegistry _registry;
  final SpreadsheetCodec _codec;
  final DataExchangeHistoryRepository _history;
  final IdGenerator _ids;
  final Clock _clock;

  static bool _numeric(FieldSpec f) =>
      f.kind == FieldKind.money ||
      f.kind == FieldKind.decimal ||
      f.kind == FieldKind.integer;

  /// The table of one selection, and how many records it holds.
  Future<Result<(TabularData, int)>> table(ExportSelection selection) async {
    final adapter = _registry.byId(selection.datasetId);
    if (adapter == null) {
      return const Result.failure(ValidationFailure('Unknown dataset.'));
    }
    final loaded = await adapter.records();
    final all = loaded.valueOrNull;
    if (all == null) {
      return Result.failure(loaded.failureOrNull!);
    }
    final records = RecordFilter.apply(all, selection);
    final spec = adapter.spec;
    final fields = [
      for (final f in spec.fields)
        if (f.technical ||
            selection.columns == null ||
            selection.columns!.contains(f.key))
          f,
    ];
    final data = TabularData(
      name: spec.id,
      headers: [for (final f in fields) f.key],
      numericColumns: {
        for (var i = 0; i < fields.length; i++)
          if (_numeric(fields[i])) i,
      },
      rows: [
        for (final r in records)
          [
            for (final f in fields)
              f.key == 'id' && f.technical ? r.id : (r.values[f.key] ?? ''),
          ],
      ],
    );
    return Result.success((data, records.length));
  }

  String _stamp() {
    final n = _clock.now().toUtc();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${n.year}${two(n.month)}${two(n.day)}_${two(n.hour)}${two(n.minute)}';
  }

  /// Builds the file for [selections] in [format] and records it in the
  /// history.
  Future<Result<ExportedFile>> call(
    List<ExportSelection> selections,
    ExportFormat format,
  ) async {
    if (selections.isEmpty) {
      return const Result.failure(
        ValidationFailure('Choose at least one dataset to export.'),
      );
    }
    final started = _clock.now();
    final tables = <TabularData>[];
    final counts = <String, int>{};
    for (final s in selections) {
      final built = await table(s);
      final pair = built.valueOrNull;
      if (pair == null) {
        return Result.failure(built.failureOrNull!);
      }
      tables.add(pair.$1);
      counts[s.datasetId] = pair.$2;
    }
    final stamp = _stamp();
    final String name;
    final String mime;
    final Uint8List bytes;
    if (format == ExportFormat.xlsx) {
      name = selections.length == 1
          ? 'inventrix_${selections.first.datasetId}_$stamp.xlsx'
          : 'inventrix_export_$stamp.xlsx';
      mime =
          'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';
      bytes = _codec.writeWorkbook(tables);
    } else if (tables.length == 1) {
      name = 'inventrix_${selections.first.datasetId}_$stamp.csv';
      mime = 'text/csv';
      bytes = CsvCodec.encode(tables.first);
    } else {
      name = 'inventrix_export_$stamp.zip';
      mime = 'application/zip';
      bytes = _codec.writeZip({
        for (final t in tables) '${t.name}.csv': CsvCodec.encode(t),
      });
    }
    final file = ExportedFile(
      fileName: name,
      bytes: bytes,
      mimeType: mime,
      counts: counts,
    );
    await _history.add(
      HistoryEntry(
        id: _ids.newId(),
        kind: HistoryKind.export,
        datasets: counts.keys.join(','),
        fileName: name,
        status: 'completed',
        startedAt: started,
        finishedAt: _clock.now(),
        format: format == ExportFormat.xlsx
            ? 'xlsx'
            : (tables.length == 1 ? 'csv' : 'zip'),
        totalRows: file.totalRecords,
      ),
    );
    return Result.success(file);
  }
}
