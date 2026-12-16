import 'dart:typed_data';

import 'package:inventrix/core/errors/failure.dart';
import 'package:inventrix/core/result/result.dart';
import 'package:inventrix/core/services/clock.dart';
import 'package:inventrix/core/services/id_generator.dart';
import 'package:inventrix/features/data_exchange/domain/entities/export_models.dart';
import 'package:inventrix/features/data_exchange/domain/entities/history_entry.dart';
import 'package:inventrix/features/data_exchange/domain/repositories/data_exchange_history_repository.dart';
import 'package:inventrix/features/data_exchange/interchange/domain/package/package_builder.dart';
import 'package:inventrix/features/data_exchange/interchange/domain/package/package_models.dart';
import 'package:inventrix/features/data_exchange/interchange/domain/package/package_reader.dart';
import 'package:inventrix/features/data_exchange/interchange/domain/package/package_validator.dart';
import 'package:inventrix/features/data_exchange/interchange/domain/ports/interchange_ports.dart';
import 'package:inventrix/features/data_exchange/interchange/domain/schema/interchange_modules.dart';

/// A file that was read and validated, ready for the preview and, if the
/// user confirms, the import.
final class PreparedImport {
  /// Creates the prepared import.
  const PreparedImport({required this.validation, required this.fileName});

  /// The validation.
  final ValidationResult validation;

  /// The file name.
  final String fileName;

  /// The preview for [mode].
  ImportPreview preview(ImportMode mode) => validation.preview(mode);
}

/// What an executed import did.
final class ImportSummary {
  /// Creates the summary.
  const ImportSummary({
    required this.moduleLabel,
    required this.outcomes,
    required this.mode,
  });

  /// Module name.
  final String moduleLabel;

  /// Per sheet.
  final List<TableOutcome> outcomes;

  /// The mode used.
  final ImportMode mode;

  /// Rows added.
  int get inserted => outcomes.fold(0, (a, o) => a + o.inserted);

  /// Rows updated.
  int get updated => outcomes.fold(0, (a, o) => a + o.updated);

  /// Rows left as they were.
  int get unchanged => outcomes.fold(0, (a, o) => a + o.unchanged);
}

class _ImportCancelled implements Exception {
  const _ImportCancelled();
}

/// Export and import of complete module packages.
final class InterchangeService {
  /// Creates the service.
  const InterchangeService({
    required this.builder,
    required this.packageReader,
    required this.validator,
    required this.writer,
    required this.history,
    required this.ids,
    required this.clock,
    required this.source,
    this.heavy = runInline,
  });

  /// Builds export packages.
  final PackageBuilder builder;

  /// Reads files.
  final PackageReader packageReader;

  /// Validates files.
  final PackageValidator validator;

  /// Writes imported rows.
  final InterchangeWriter writer;

  /// Import and export history (shared with the simple import / export).
  final DataExchangeHistoryRepository history;

  /// Id generator for history entries.
  final IdGenerator ids;

  /// Clock.
  final Clock clock;

  /// Reader of stored rows (record counts).
  final InterchangeReader source;

  /// Runs file decoding off the UI isolate.
  final HeavyRunner heavy;

  /// Number of records per module for the main screen: the primary dataset
  /// (the first sheet that is not a lookup) is not guessed; the total over
  /// all sheets is shown per sheet instead.
  Future<Map<String, int>> sheetCounts(ModuleDef module) async => {
    for (final s in module.sheets) s.sheet: await source.countRows(s),
  };

  /// When each module was last exported (by module label), newest wins.
  Future<Map<String, DateTime>> lastExports() async {
    final r = await history.list(HistoryKind.export, limit: 200);
    final out = <String, DateTime>{};
    for (final e in r.valueOrNull ?? const <HistoryEntry>[]) {
      if (e.completed &&
          e.format != null &&
          e.message?.startsWith('Complete ') == true) {
        final prev = out[e.datasets];
        if (prev == null || e.finishedAt.isAfter(prev)) {
          out[e.datasets] = e.finishedAt;
        }
      }
    }
    return out;
  }

  /// Exports [module] completely.
  Future<Result<ModulePackage>> export(
    ModuleDef module,
    ExportFormat format, {
    void Function(double progress, String message)? onProgress,
    bool Function()? isCancelled,
  }) async {
    final started = clock.now();
    try {
      final pkg = await builder.build(
        module,
        format,
        now: started,
        onProgress: onProgress,
        isCancelled: isCancelled,
      );
      await history.add(
        HistoryEntry(
          id: ids.newId(),
          kind: HistoryKind.export,
          datasets: module.label,
          fileName: pkg.fileName,
          status: 'completed',
          startedAt: started,
          finishedAt: clock.now(),
          format: format == ExportFormat.xlsx ? 'xlsx' : 'zip',
          totalRows: pkg.totalRows,
          message: 'Complete ${module.label} package',
        ),
      );
      return Result.success(pkg);
    } on ExportCancelled {
      return const Result.failure(ValidationFailure('Export cancelled.'));
    } on Object catch (error, stack) {
      return Result.failure(
        ExportFailure(
          'The export failed: nothing was saved.',
          cause: error,
          stackTrace: stack,
        ),
      );
    }
  }

  /// An empty template of [module]: every sheet with its exact headers and
  /// no rows. Filled in and imported, it goes through the same validation as
  /// any export. Not recorded in the history.
  Future<Result<ModulePackage>> exportTemplate(
    ModuleDef module,
    ExportFormat format,
  ) async {
    try {
      return Result.success(
        await builder.build(module, format, now: clock.now(), template: true),
      );
    } on Object catch (error, stack) {
      return Result.failure(
        ExportFailure(
          'The template could not be created.',
          cause: error,
          stackTrace: stack,
        ),
      );
    }
  }

  /// Reads and validates a file.
  Future<Result<PreparedImport>> prepare(
    String fileName,
    Uint8List bytes,
  ) async {
    final reader = packageReader;
    final Result<ReadPackage> read;
    try {
      read = await heavy(() => reader.read(fileName, bytes));
    } on Object catch (error, stack) {
      return Result.failure(
        ValidationFailure(
          'The file could not be read.',
          cause: error,
          stackTrace: stack,
        ),
      );
    }
    final file = read.valueOrNull;
    if (file == null) {
      return Result.failure(read.failureOrNull!);
    }
    try {
      final validation = await validator.validate(file);
      return Result.success(
        PreparedImport(validation: validation, fileName: fileName),
      );
    } on Object catch (error, stack) {
      return Result.failure(
        ValidationFailure(
          'The file could not be validated.',
          cause: error,
          stackTrace: stack,
        ),
      );
    }
  }

  /// Writes a validated import in one transaction. Nothing is written when
  /// the validation has errors.
  Future<Result<ImportSummary>> execute(
    PreparedImport prepared,
    ImportMode mode, {
    void Function(double progress, String message)? onProgress,
    bool Function()? isCancelled,
  }) async {
    final v = prepared.validation;
    final module = v.module;
    if (module == null || v.hasErrors) {
      return const Result.failure(
        ValidationFailure('The file has errors; nothing was imported.'),
      );
    }
    final effective = module.kind == ModuleKind.historical
        ? ImportMode.insertNew
        : mode;
    final started = clock.now();
    final outcomes = <TableOutcome>[];
    try {
      await writer.inTransaction(() async {
        var i = 0;
        for (final s in v.sheets) {
          if (isCancelled?.call() ?? false) {
            throw const _ImportCancelled();
          }
          onProgress?.call(i / v.sheets.length, 'Writing ${s.sheet.sheet}');
          outcomes.add(
            await writer.writeRows(
              module,
              s.sheet,
              s.rows,
              effective,
              s.existingKeys,
            ),
          );
          i++;
        }
        await writer.finishModule(module);
      });
      onProgress?.call(1, 'Done');
      final summary = ImportSummary(
        moduleLabel: module.label,
        outcomes: outcomes,
        mode: effective,
      );
      await _record(prepared, 'completed', started, summary: summary);
      return Result.success(summary);
    } on _ImportCancelled {
      await _record(prepared, 'cancelled', started, message: 'Cancelled.');
      return const Result.failure(
        ValidationFailure('Import cancelled; nothing was changed.'),
      );
    } on Object catch (error, stack) {
      await _record(
        prepared,
        'failed',
        started,
        message: 'Rolled back: $error',
      );
      return Result.failure(
        DatabaseFailure(
          'The import failed and was rolled back; nothing was changed. '
          '$error',
          cause: error,
          stackTrace: stack,
        ),
      );
    }
  }

  Future<void> _record(
    PreparedImport p,
    String status,
    DateTime started, {
    ImportSummary? summary,
    String? message,
  }) async {
    try {
      await history.add(
        HistoryEntry(
          id: ids.newId(),
          kind: HistoryKind.import,
          datasets: p.validation.module?.label ?? '',
          fileName: p.fileName,
          status: status,
          startedAt: started,
          finishedAt: clock.now(),
          mode: summary?.mode.name,
          format: 'package',
          totalRows: p.validation.sheets.fold(0, (a, s) => a + s.total),
          inserted: summary?.inserted ?? 0,
          updated: summary?.updated ?? 0,
          skipped: summary?.unchanged ?? 0,
          failed: p.validation.sheets.fold(0, (a, s) => a + s.invalid),
          message: message,
        ),
      );
    } on Object {
      // History is best effort; the import result stands.
    }
  }

  /// The validation report as CSV text (one line per finding).
  static String reportCsv(ImportPreview preview) {
    String q(String? s) {
      final t = s ?? '';
      final safe = t.isNotEmpty && '=+-@\t\r'.contains(t[0]) ? "'$t" : t;
      return '"${safe.replaceAll('"', '""')}"';
    }

    final b = StringBuffer()
      ..write('\uFEFF')
      ..write('severity,sheet,row,column,value,message\r\n');
    for (final i in preview.issues) {
      b.write(
        '${i.isError ? 'error' : 'warning'},${q(i.sheet)},${i.row ?? ''},'
        '${q(i.column)},${q(i.value)},${q(i.message)}\r\n',
      );
    }
    return b.toString();
  }
}
