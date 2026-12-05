import 'dart:typed_data';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:inventrix/features/data_exchange/domain/entities/import_models.dart';
import 'package:inventrix/features/data_exchange/domain/entities/tabular_data.dart';
import 'package:inventrix/features/data_exchange/domain/services/data_file_gateway.dart';
import 'package:inventrix/features/data_exchange/domain/services/dataset_registry.dart';
import 'package:inventrix/features/data_exchange/domain/services/error_report.dart';
import 'package:inventrix/features/data_exchange/domain/services/header_matcher.dart';
import 'package:inventrix/features/data_exchange/domain/usecases/commit_import.dart';
import 'package:inventrix/features/data_exchange/domain/usecases/load_import_file.dart';
import 'package:inventrix/features/data_exchange/domain/usecases/plan_import.dart';

/// The steps of the import wizard.
enum ImportStep {
  /// Choose the file.
  file,

  /// Choose the dataset (and the sheet).
  dataset,

  /// Map the columns.
  mapping,

  /// Choose what the import may do.
  mode,

  /// Review and choose rows.
  rows,

  /// Done.
  result,
}

/// Which rows the list shows.
enum RowFilterKind {
  /// All rows.
  all,

  /// New records.
  create,

  /// Updates.
  update,

  /// Invalid rows.
  invalid,

  /// Skipped and unchanged rows.
  other,
}

/// State of the import wizard.
final class DataImportState extends Equatable {
  /// Creates a state.
  const DataImportState({
    this.step = ImportStep.file,
    this.file,
    this.sheetIndex = 0,
    this.datasetId,
    this.mapping = const ColumnMapping({}),
    this.mode = ImportMode.addAndUpdate,
    this.plan,
    this.selectedRows = const {},
    this.filter = RowFilterKind.all,
    this.query = '',
    this.busy = false,
    this.error,
    this.outcome,
    this.message,
  });

  /// Current step.
  final ImportStep step;

  /// The loaded file.
  final LoadedImportFile? file;

  /// The chosen sheet.
  final int sheetIndex;

  /// The chosen dataset.
  final String? datasetId;

  /// Column mapping.
  final ColumnMapping mapping;

  /// Import mode.
  final ImportMode mode;

  /// The dry-run plan.
  final ImportPlan? plan;

  /// Row numbers chosen for import.
  final Set<int> selectedRows;

  /// Row list filter.
  final RowFilterKind filter;

  /// Row list search text.
  final String query;

  /// Whether work is running.
  final bool busy;

  /// A problem to show.
  final String? error;

  /// The result of a finished import.
  final ImportOutcome? outcome;

  /// A short confirmation.
  final String? message;

  /// The chosen sheet's table.
  TabularData? get table {
    final f = file;
    if (f == null || f.sheets.isEmpty) {
      return null;
    }
    return f.sheets[sheetIndex.clamp(0, f.sheets.length - 1)];
  }

  /// Rows of the plan that pass the list filter and search.
  List<PlannedRow> get visibleRows {
    final needle = query.trim().toLowerCase();
    return [
      for (final r in plan?.rows ?? const <PlannedRow>[])
        if (switch (filter) {
              RowFilterKind.all => true,
              RowFilterKind.create => r.action == RowAction.create,
              RowFilterKind.update => r.action == RowAction.update,
              RowFilterKind.invalid => r.action == RowAction.invalid,
              RowFilterKind.other =>
                r.action == RowAction.skip || r.action == RowAction.unchanged,
            } &&
            (needle.isEmpty ||
                r.title.toLowerCase().contains(needle) ||
                r.values.values.any((v) => v.toLowerCase().contains(needle))))
          r,
    ];
  }

  /// How many selected rows will be written.
  int get selectedCount => [
    for (final r in plan?.rows ?? const <PlannedRow>[])
      if (r.committable && selectedRows.contains(r.rowNumber)) r,
  ].length;

  /// Copy with changes.
  DataImportState copyWith({
    ImportStep? step,
    LoadedImportFile? file,
    int? sheetIndex,
    String? datasetId,
    ColumnMapping? mapping,
    ImportMode? mode,
    ImportPlan? plan,
    bool clearPlan = false,
    Set<int>? selectedRows,
    RowFilterKind? filter,
    String? query,
    bool? busy,
    String? error,
    bool clearError = false,
    ImportOutcome? outcome,
    String? message,
  }) => DataImportState(
    step: step ?? this.step,
    file: file ?? this.file,
    sheetIndex: sheetIndex ?? this.sheetIndex,
    datasetId: datasetId ?? this.datasetId,
    mapping: mapping ?? this.mapping,
    mode: mode ?? this.mode,
    plan: clearPlan ? null : (plan ?? this.plan),
    selectedRows: selectedRows ?? this.selectedRows,
    filter: filter ?? this.filter,
    query: query ?? this.query,
    busy: busy ?? this.busy,
    error: clearError ? null : (error ?? this.error),
    outcome: outcome ?? this.outcome,
    message: message,
  );

  @override
  List<Object?> get props => [
    step,
    file?.fileName,
    sheetIndex,
    datasetId,
    mapping,
    mode,
    plan,
    selectedRows,
    filter,
    query,
    busy,
    error,
    outcome,
    message,
  ];
}

/// Drives the guided import: file, dataset / sheet, column mapping, mode,
/// row selection with a full preview, and the final all-or-nothing commit.
class DataImportCubit extends Cubit<DataImportState> {
  /// Creates the cubit.
  DataImportCubit({
    required DatasetRegistry registry,
    required LoadImportFile load,
    required PlanImport plan,
    required CommitImport commit,
    required DataFileGateway files,
  }) : _registry = registry,
       _load = load,
       _plan = plan,
       _commit = commit,
       _files = files,
       super(const DataImportState());

  final DatasetRegistry _registry;
  final LoadImportFile _load;
  final PlanImport _plan;
  final CommitImport _commit;
  final DataFileGateway _files;

  /// Opens the file picker and reads the chosen file.
  Future<void> pickFile() async {
    emit(state.copyWith(busy: true, clearError: true));
    try {
      final picked = await _files.pickImportFile();
      if (picked == null) {
        emit(state.copyWith(busy: false));
        return;
      }
      loadBytes(picked.name, picked.bytes);
    } on Object {
      emit(state.copyWith(busy: false, error: 'The file could not be read.'));
    }
  }

  /// Reads [bytes] as the file called [name] (also used by tests).
  void loadBytes(String name, Uint8List bytes) {
    final loaded = _load(name, bytes);
    final file = loaded.valueOrNull;
    if (file == null) {
      emit(state.copyWith(busy: false, error: loaded.failureOrNull!.message));
      return;
    }
    emit(
      DataImportState(
        step: ImportStep.dataset,
        file: file,
        datasetId: _suggest(file.sheets.first),
        mapping: const ColumnMapping({}),
      ),
    );
    _autoMap();
  }

  /// The dataset whose columns fit [table] best, if any fit.
  String? _suggest(TabularData table) {
    String? best;
    var score = 0;
    for (final a in _registry.adapters.where((a) => !a.spec.exportOnly)) {
      final s = HeaderMatcher.score(a.spec, table.headers);
      if (s > score) {
        score = s;
        best = a.spec.id;
      }
    }
    return best;
  }

  /// Chooses the sheet (workbook / ZIP) and suggests its dataset.
  void selectSheet(int index) {
    final file = state.file;
    if (file == null || index < 0 || index >= file.sheets.length) {
      return;
    }
    emit(
      state.copyWith(
        sheetIndex: index,
        datasetId: _suggest(file.sheets[index]) ?? state.datasetId,
        clearPlan: true,
      ),
    );
    _autoMap();
  }

  /// Chooses the dataset the file represents.
  void selectDataset(String id) {
    emit(state.copyWith(datasetId: id, clearPlan: true, clearError: true));
    _autoMap();
  }

  void _autoMap() {
    final table = state.table;
    final id = state.datasetId;
    if (table == null || id == null) {
      return;
    }
    emit(
      state.copyWith(
        mapping: HeaderMatcher.autoMap(_registry.byId(id)!.spec, table.headers),
      ),
    );
  }

  /// Maps [field] to the file column [index] (`null`: not mapped).
  void setMapping(String field, int? index) =>
      emit(state.copyWith(mapping: state.mapping.with_(field, index)));

  /// Chooses the import mode.
  void setMode(ImportMode mode) =>
      emit(state.copyWith(mode: mode, clearPlan: true));

  /// Moves forward; the preview is built when entering the row step.
  Future<void> next() async {
    switch (state.step) {
      case ImportStep.file:
        break;
      case ImportStep.dataset:
        if (state.datasetId == null) {
          emit(state.copyWith(error: 'Choose what this file contains.'));
          return;
        }
        emit(state.copyWith(step: ImportStep.mapping, clearError: true));
      case ImportStep.mapping:
        emit(state.copyWith(step: ImportStep.mode, clearError: true));
      case ImportStep.mode:
        await _buildPlan();
      case ImportStep.rows:
        await commit();
      case ImportStep.result:
        break;
    }
  }

  /// Goes back one step.
  void back() {
    if (state.step.index > 0 && state.step != ImportStep.result) {
      emit(
        state.copyWith(
          step: ImportStep.values[state.step.index - 1],
          clearError: true,
        ),
      );
    }
  }

  Future<void> _buildPlan() async {
    final table = state.table;
    final id = state.datasetId;
    if (table == null || id == null) {
      return;
    }
    emit(state.copyWith(busy: true, clearError: true));
    final result = await _plan(
      datasetId: id,
      table: table,
      mapping: state.mapping,
      mode: state.mode,
      templateVersion: state.file?.templateVersions[id],
    );
    final plan = result.valueOrNull;
    if (plan == null) {
      emit(state.copyWith(busy: false, error: result.failureOrNull!.message));
      return;
    }
    emit(
      state.copyWith(
        busy: false,
        step: ImportStep.rows,
        plan: plan,
        // Everything that can be imported starts selected; the user narrows
        // it down.
        selectedRows: {
          for (final r in plan.rows)
            if (r.committable) r.rowNumber,
        },
        filter: RowFilterKind.all,
        query: '',
      ),
    );
  }

  /// Sets the row list filter.
  void setFilter(RowFilterKind filter) =>
      emit(state.copyWith(filter: filter));

  /// Sets the row list search text.
  void setQuery(String text) => emit(state.copyWith(query: text));

  /// Selects or deselects one row.
  void toggleRow(int rowNumber) {
    final row = state.plan?.row(rowNumber);
    if (row == null || !row.committable) {
      return;
    }
    final next = {...state.selectedRows};
    if (!next.remove(rowNumber)) {
      next.add(rowNumber);
    }
    emit(state.copyWith(selectedRows: next));
  }

  /// Selects every importable row that is currently shown.
  void selectShown() => emit(
    state.copyWith(
      selectedRows: {
        ...state.selectedRows,
        for (final r in state.visibleRows)
          if (r.committable) r.rowNumber,
      },
    ),
  );

  /// Deselects every row that is currently shown.
  void clearShown() => emit(
    state.copyWith(
      selectedRows: {...state.selectedRows}
        ..removeAll(state.visibleRows.map((r) => r.rowNumber)),
    ),
  );

  /// Writes the selected rows (all or nothing).
  Future<void> commit() async {
    final plan = state.plan;
    final file = state.file;
    if (plan == null || file == null) {
      return;
    }
    emit(state.copyWith(busy: true, clearError: true));
    final result = await _commit(
      plan: plan,
      selectedRows: state.selectedRows,
      fileName: file.fileName,
      format: file.kind,
    );
    result.when(
      success: (outcome) => emit(
        state.copyWith(
          busy: false,
          step: ImportStep.result,
          outcome: outcome,
        ),
      ),
      failure: (f) => emit(state.copyWith(busy: false, error: f.message)),
    );
  }

  /// Delivers the error report of the current plan as CSV.
  Future<void> shareErrorReport() async {
    final plan = state.plan;
    if (plan == null) {
      return;
    }
    try {
      await _files.deliver(
        fileName: 'import_errors.csv',
        bytes: ErrorReport.csv(plan),
        mimeType: 'text/csv',
        share: true,
      );
    } on Object {
      emit(state.copyWith(error: 'The report could not be shared.'));
    }
  }

  /// Starts over.
  void reset() => emit(const DataImportState());
}
