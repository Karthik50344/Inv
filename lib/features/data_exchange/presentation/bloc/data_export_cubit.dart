import 'dart:typed_data';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:inventrix/features/data_exchange/domain/entities/data_record.dart';
import 'package:inventrix/features/data_exchange/domain/entities/export_models.dart';
import 'package:inventrix/features/data_exchange/domain/services/data_file_gateway.dart';
import 'package:inventrix/features/data_exchange/domain/services/dataset_registry.dart';
import 'package:inventrix/features/data_exchange/domain/services/record_filter.dart';
import 'package:inventrix/features/data_exchange/domain/usecases/export_data.dart';

/// The steps of the export wizard.
enum ExportStep {
  /// Which datasets.
  datasets,

  /// Which records of each.
  records,

  /// Which columns of each.
  columns,

  /// CSV or Excel.
  format,

  /// Review and export.
  review,
}

/// State of the export wizard.
final class DataExportState extends Equatable {
  /// Creates a state.
  const DataExportState({
    this.step = ExportStep.datasets,
    this.selected = const [],
    this.records = const {},
    this.ids = const {},
    this.query = const {},
    this.status = const {},
    this.columns = const {},
    this.format = ExportFormat.xlsx,
    this.busy = false,
    this.error,
    this.result,
    this.message,
  });

  /// Current step.
  final ExportStep step;

  /// Chosen dataset ids, in dependency order.
  final List<String> selected;

  /// Loaded records per dataset.
  final Map<String, List<DataRecord>> records;

  /// Specific records chosen per dataset (absent: all that match).
  final Map<String, Set<String>> ids;

  /// Text filter per dataset.
  final Map<String, String> query;

  /// Status filter per dataset.
  final Map<String, RecordStatus> status;

  /// Chosen columns per dataset (absent: all).
  final Map<String, Set<String>> columns;

  /// File format.
  final ExportFormat format;

  /// Whether work is running.
  final bool busy;

  /// A problem to show.
  final String? error;

  /// The built file.
  final ExportedFile? result;

  /// A short confirmation.
  final String? message;

  /// The selection of dataset [id] as the export use case takes it.
  ExportSelection selectionOf(String id) => ExportSelection(
    datasetId: id,
    ids: ids[id],
    query: query[id] ?? '',
    status: status[id] ?? RecordStatus.all,
    columns: columns[id],
  );

  /// Records of [id] that match its filters (ignoring chosen records).
  List<DataRecord> matching(String id) => RecordFilter.apply(
    records[id] ?? const [],
    ExportSelection(
      datasetId: id,
      query: query[id] ?? '',
      status: status[id] ?? RecordStatus.all,
    ),
  );

  /// How many records of [id] will be exported.
  int countOf(String id) => RecordFilter.apply(
    records[id] ?? const [],
    selectionOf(id),
  ).length;

  /// Copy with changes. Pass `clear*` to remove a message.
  DataExportState copyWith({
    ExportStep? step,
    List<String>? selected,
    Map<String, List<DataRecord>>? records,
    Map<String, Set<String>>? ids,
    Map<String, String>? query,
    Map<String, RecordStatus>? status,
    Map<String, Set<String>>? columns,
    ExportFormat? format,
    bool? busy,
    String? error,
    bool clearError = false,
    ExportedFile? result,
    bool clearResult = false,
    String? message,
  }) => DataExportState(
    step: step ?? this.step,
    selected: selected ?? this.selected,
    records: records ?? this.records,
    ids: ids ?? this.ids,
    query: query ?? this.query,
    status: status ?? this.status,
    columns: columns ?? this.columns,
    format: format ?? this.format,
    busy: busy ?? this.busy,
    error: clearError ? null : (error ?? this.error),
    result: clearResult ? null : (result ?? this.result),
    message: message,
  );

  @override
  List<Object?> get props => [
    step,
    selected,
    records,
    ids,
    query,
    status,
    columns,
    format,
    busy,
    error,
    result,
    message,
  ];
}

/// Drives the guided export: datasets, records, columns, format, review.
class DataExportCubit extends Cubit<DataExportState> {
  /// Creates the cubit.
  DataExportCubit({
    required DatasetRegistry registry,
    required ExportData export,
    required DataFileGateway files,
  }) : _registry = registry,
       _export = export,
       _files = files,
       super(const DataExportState());

  final DatasetRegistry _registry;
  final ExportData _export;
  final DataFileGateway _files;

  /// Toggles a dataset.
  void toggleDataset(String id) {
    final next = {...state.selected};
    if (!next.remove(id)) {
      next.add(id);
    }
    emit(
      state.copyWith(
        selected: [
          for (final a in _registry.adapters)
            if (next.contains(a.spec.id)) a.spec.id,
        ],
        clearError: true,
      ),
    );
  }

  /// Moves to the next step (loading records when needed).
  Future<void> next() async {
    if (state.selected.isEmpty) {
      emit(state.copyWith(error: 'Choose at least one dataset.'));
      return;
    }
    switch (state.step) {
      case ExportStep.datasets:
        await _loadRecords();
        emit(state.copyWith(step: ExportStep.records));
      case ExportStep.records:
        if (state.selected.any((id) => state.countOf(id) == 0)) {
          emit(
            state.copyWith(
              error: 'A chosen dataset has no records to export. Change the '
                  'filters or remove it.',
            ),
          );
          return;
        }
        emit(state.copyWith(step: ExportStep.columns, clearError: true));
      case ExportStep.columns:
        emit(state.copyWith(step: ExportStep.format, clearError: true));
      case ExportStep.format:
        emit(state.copyWith(step: ExportStep.review, clearError: true));
      case ExportStep.review:
        break;
    }
  }

  /// Goes back one step.
  void back() {
    if (state.step.index > 0) {
      emit(
        state.copyWith(
          step: ExportStep.values[state.step.index - 1],
          clearError: true,
          clearResult: true,
        ),
      );
    }
  }

  Future<void> _loadRecords() async {
    emit(state.copyWith(busy: true, clearError: true));
    final loaded = <String, List<DataRecord>>{};
    for (final id in state.selected) {
      final result = await _registry.byId(id)!.records();
      final list = result.valueOrNull;
      if (list == null) {
        emit(state.copyWith(busy: false, error: result.failureOrNull!.message));
        return;
      }
      loaded[id] = list;
    }
    emit(state.copyWith(busy: false, records: loaded));
  }

  /// Sets the text filter of [id].
  void setQuery(String id, String text) =>
      emit(state.copyWith(query: {...state.query, id: text}));

  /// Sets the status filter of [id].
  void setStatus(String id, RecordStatus value) =>
      emit(state.copyWith(status: {...state.status, id: value}));

  /// Chooses exactly the records matching the filters of [id] (select all).
  void selectAllMatching(String id) => emit(
    state.copyWith(
      ids: {...state.ids, id: {for (final r in state.matching(id)) r.id}},
    ),
  );

  /// Back to "all records that match" for [id] (clears chosen records).
  void useAllMatching(String id) {
    final next = {...state.ids}..remove(id);
    emit(state.copyWith(ids: next));
  }

  /// Clears the chosen records of [id] (none selected).
  void clearSelection(String id) =>
      emit(state.copyWith(ids: {...state.ids, id: <String>{}}));

  /// Adds or removes one record from the chosen records of [id].
  void toggleRecord(String id, String recordId) {
    final current = {
      ...(state.ids[id] ?? {for (final r in state.matching(id)) r.id}),
    };
    if (!current.remove(recordId)) {
      current.add(recordId);
    }
    emit(state.copyWith(ids: {...state.ids, id: current}));
  }

  /// Adds or removes one column of [id].
  void toggleColumn(String id, String key) {
    final spec = _registry.byId(id)!.spec;
    final current = {
      ...(state.columns[id] ??
          {
            for (final f in spec.fields)
              if (!f.technical) f.key,
          }),
    };
    if (!current.remove(key)) {
      current.add(key);
    }
    emit(state.copyWith(columns: {...state.columns, id: current}));
  }

  /// Chooses the file format.
  void setFormat(ExportFormat value) => emit(state.copyWith(format: value));

  /// Builds the file.
  Future<void> export() async {
    emit(state.copyWith(busy: true, clearError: true, clearResult: true));
    final result = await _export([
      for (final id in state.selected) state.selectionOf(id),
    ], state.format);
    result.when(
      success: (file) => emit(state.copyWith(busy: false, result: file)),
      failure: (f) => emit(state.copyWith(busy: false, error: f.message)),
    );
  }

  /// Shares or saves the built file.
  Future<void> deliver({required bool share}) async {
    final file = state.result;
    if (file == null) {
      return;
    }
    emit(state.copyWith(busy: true, clearError: true));
    try {
      final done = await _files.deliver(
        fileName: file.fileName,
        bytes: Uint8List.fromList(file.bytes),
        mimeType: file.mimeType,
        share: share,
      );
      emit(
        state.copyWith(
          busy: false,
          message: done ? (share ? 'Shared.' : 'Saved.') : null,
        ),
      );
    } on Object {
      emit(state.copyWith(busy: false, error: 'The file could not be saved.'));
    }
  }
}
