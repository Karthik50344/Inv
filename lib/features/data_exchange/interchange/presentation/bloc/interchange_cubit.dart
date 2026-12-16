import 'dart:convert';
import 'dart:typed_data';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:inventrix/features/data_exchange/domain/entities/export_models.dart';
import 'package:inventrix/features/data_exchange/domain/services/data_file_gateway.dart';
import 'package:inventrix/features/data_exchange/interchange/domain/package/package_models.dart';
import 'package:inventrix/features/data_exchange/interchange/domain/schema/interchange_modules.dart';
import 'package:inventrix/features/data_exchange/interchange/domain/usecases/interchange_service.dart';

/// Which part of the screen is showing.
enum InterchangeView {
  /// Operation cards and module list.
  home,

  /// A file was read; the validation preview is showing.
  importReview,

  /// An import finished.
  importDone,
}

/// State of the Import & Export screen.
final class InterchangeState extends Equatable {
  /// Creates a state.
  const InterchangeState({
    this.view = InterchangeView.home,
    this.operation = Operation.export,
    this.counts = const {},
    this.lastExports = const {},
    this.loading = true,
    this.format = ExportFormat.xlsx,
    this.busy = false,
    this.progress,
    this.progressLabel,
    this.exportedModule,
    this.prepared,
    this.mode = ImportMode.insertNew,
    this.summary,
    this.error,
    this.message,
  });

  /// Export or import selected on the home view.
  final Operation operation;

  /// The view.
  final InterchangeView view;

  /// Rows per sheet per module id.
  final Map<String, Map<String, int>> counts;

  /// Last export time per module id.
  final Map<String, DateTime> lastExports;

  /// Whether record counts are loading.
  final bool loading;

  /// Chosen export format.
  final ExportFormat format;

  /// Whether export / import work is running.
  final bool busy;

  /// 0..1 while [busy].
  final double? progress;

  /// What is happening.
  final String? progressLabel;

  /// The module being exported.
  final String? exportedModule;

  /// The validated file under review.
  final PreparedImport? prepared;

  /// Import mode.
  final ImportMode mode;

  /// Result of the last import.
  final ImportSummary? summary;

  /// A problem to show.
  final String? error;

  /// A confirmation to show.
  final String? message;

  /// The preview of [prepared] for the chosen [mode].
  ImportPreview? get preview => prepared?.preview(mode);

  /// Copy with changes.
  InterchangeState copyWith({
    Operation? operation,
    InterchangeView? view,
    Map<String, Map<String, int>>? counts,
    Map<String, DateTime>? lastExports,
    bool? loading,
    ExportFormat? format,
    bool? busy,
    double? progress,
    String? progressLabel,
    String? exportedModule,
    PreparedImport? prepared,
    bool clearPrepared = false,
    ImportMode? mode,
    ImportSummary? summary,
    bool clearSummary = false,
    String? error,
    String? message,
  }) => InterchangeState(
    operation: operation ?? this.operation,
    view: view ?? this.view,
    counts: counts ?? this.counts,
    lastExports: lastExports ?? this.lastExports,
    loading: loading ?? this.loading,
    format: format ?? this.format,
    busy: busy ?? this.busy,
    progress: busy == false ? null : (progress ?? this.progress),
    progressLabel: busy == false ? null : (progressLabel ?? this.progressLabel),
    exportedModule: exportedModule ?? this.exportedModule,
    prepared: clearPrepared ? null : (prepared ?? this.prepared),
    mode: mode ?? this.mode,
    summary: clearSummary ? null : (summary ?? this.summary),
    error: error,
    message: message,
  );

  @override
  List<Object?> get props => [
    operation,
    view,
    counts,
    lastExports,
    loading,
    format,
    busy,
    progress,
    progressLabel,
    exportedModule,
    prepared,
    mode,
    summary,
    error,
    message,
  ];
}

/// The two operations of the screen.
enum Operation {
  /// Export a module.
  export,

  /// Import a file.
  import,
}

/// Drives the Import & Export screen.
class InterchangeCubit extends Cubit<InterchangeState> {
  /// Creates the cubit.
  InterchangeCubit({
    required InterchangeService service,
    required DataFileGateway files,
  }) : _service = service,
       _files = files,
       super(const InterchangeState());

  final InterchangeService _service;
  final DataFileGateway _files;
  bool _cancel = false;

  /// Loads the record counts of every module.
  Future<void> load() async {
    final counts = <String, Map<String, int>>{};
    for (final m in kInterchangeModules) {
      try {
        counts[m.id] = await _service.sheetCounts(m);
      } on Object {
        counts[m.id] = const {};
      }
    }
    final last = <String, DateTime>{};
    try {
      final byLabel = await _service.lastExports();
      for (final m in kInterchangeModules) {
        final t = byLabel[m.label];
        if (t != null) {
          last[m.id] = t;
        }
      }
    } on Object {
      // The history is informational only.
    }
    if (!isClosed) {
      emit(state.copyWith(counts: counts, lastExports: last, loading: false));
    }
  }

  /// Chooses export or import.
  void selectOperation(Operation o) => emit(state.copyWith(operation: o));

  /// Chooses the export format.
  void selectFormat(ExportFormat f) => emit(state.copyWith(format: f));

  /// Chooses the import mode.
  void selectMode(ImportMode m) => emit(state.copyWith(mode: m));

  /// Asks a running export / import to stop at the next safe point.
  void cancel() => _cancel = true;

  /// Exports [module] completely and hands the file to the user.
  Future<void> export(ModuleDef module, {required bool share}) async {
    if (state.busy) {
      return;
    }
    _cancel = false;
    emit(
      state.copyWith(
        busy: true,
        progress: 0,
        progressLabel: 'Preparing ${module.label}',
        exportedModule: module.id,
      ),
    );
    final result = await _service.export(
      module,
      state.format,
      onProgress: (p, label) {
        if (!isClosed) {
          emit(state.copyWith(busy: true, progress: p, progressLabel: label));
        }
      },
      isCancelled: () => _cancel,
    );
    final pkg = result.valueOrNull;
    if (pkg == null) {
      emit(
        state.copyWith(busy: false, error: result.failureOrNull!.userMessage),
      );
      return;
    }
    final delivered = await _files.deliver(
      fileName: pkg.fileName,
      bytes: pkg.bytes,
      mimeType: pkg.mimeType,
      share: share,
    );
    final last = await _service.lastExports();
    emit(
      state.copyWith(
        lastExports: {
          ...state.lastExports,
          for (final m in kInterchangeModules)
            if (last[m.label] != null) m.id: last[m.label]!,
        },
        busy: false,
        message: delivered
            ? '${module.label} exported: ${pkg.totalRows} records in '
                  '${pkg.counts.length} dataset(s).'
            : 'The export was not saved.',
      ),
    );
  }

  /// Saves an empty template of [module] (all sheets, exact headers).
  Future<void> exportTemplate(ModuleDef module, {required bool share}) async {
    if (state.busy) {
      return;
    }
    final result = await _service.exportTemplate(module, state.format);
    final pkg = result.valueOrNull;
    if (pkg == null) {
      emit(state.copyWith(error: result.failureOrNull!.userMessage));
      return;
    }
    final delivered = await _files.deliver(
      fileName: pkg.fileName,
      bytes: pkg.bytes,
      mimeType: pkg.mimeType,
      share: share,
    );
    emit(
      state.copyWith(
        message: delivered
            ? '${module.label} template saved.'
            : 'The template was not saved.',
      ),
    );
  }

  /// Lets the user pick a file, reads it and validates it completely.
  Future<void> pickAndValidate() async {
    if (state.busy) {
      return;
    }
    final picked = await _files.pickImportFile();
    if (picked == null) {
      return;
    }
    emit(
      state.copyWith(
        busy: true,
        progressLabel: 'Reading and validating ${picked.name}',
      ),
    );
    final result = await _service.prepare(picked.name, picked.bytes);
    final prepared = result.valueOrNull;
    if (prepared == null) {
      emit(
        state.copyWith(busy: false, error: result.failureOrNull!.userMessage),
      );
      return;
    }
    emit(
      state.copyWith(
        busy: false,
        view: InterchangeView.importReview,
        prepared: prepared,
        clearSummary: true,
      ),
    );
  }

  /// Writes the validated file.
  Future<void> confirmImport() async {
    final prepared = state.prepared;
    if (prepared == null || state.busy) {
      return;
    }
    _cancel = false;
    emit(state.copyWith(busy: true, progress: 0, progressLabel: 'Starting'));
    final result = await _service.execute(
      prepared,
      state.mode,
      onProgress: (p, label) {
        if (!isClosed) {
          emit(state.copyWith(busy: true, progress: p, progressLabel: label));
        }
      },
      isCancelled: () => _cancel,
    );
    final summary = result.valueOrNull;
    if (summary == null) {
      emit(
        state.copyWith(busy: false, error: result.failureOrNull!.userMessage),
      );
      return;
    }
    emit(
      state.copyWith(
        busy: false,
        view: InterchangeView.importDone,
        summary: summary,
        clearPrepared: true,
      ),
    );
    await load();
  }

  /// Saves the validation report of the current file as CSV.
  Future<void> saveReport() async {
    final preview = state.preview;
    if (preview == null) {
      return;
    }
    final text = InterchangeService.reportCsv(preview);
    final ok = await _files.deliver(
      fileName: 'validation_report.csv',
      bytes: Uint8List.fromList(utf8.encode(text)),
      mimeType: 'text/csv',
      share: false,
    );
    emit(
      state.copyWith(
        message: ok ? 'Validation report saved.' : 'The report was not saved.',
      ),
    );
  }

  /// Back to the home view.
  void backToHome() => emit(
    state.copyWith(
      view: InterchangeView.home,
      clearPrepared: true,
      clearSummary: true,
    ),
  );
}
