import 'dart:convert';
import 'dart:typed_data';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:inventrix/features/data_exchange/domain/entities/export_models.dart';
import 'package:inventrix/features/data_exchange/domain/entities/history_entry.dart';
import 'package:inventrix/features/data_exchange/domain/services/data_file_gateway.dart';
import 'package:inventrix/features/data_exchange/domain/usecases/build_template.dart';
import 'package:inventrix/features/data_exchange/domain/usecases/history_use_cases.dart';

/// State of the Import & Export Center.
final class DataCenterState extends Equatable {
  /// Creates a state.
  const DataCenterState({
    this.loading = true,
    this.imports = const [],
    this.exports = const [],
    this.error,
    this.message,
  });

  /// Whether the history is loading.
  final bool loading;

  /// Recent imports, newest first.
  final List<HistoryEntry> imports;

  /// Recent exports, newest first.
  final List<HistoryEntry> exports;

  /// A problem to show.
  final String? error;

  /// A short confirmation.
  final String? message;

  @override
  List<Object?> get props => [loading, imports, exports, error, message];
}

/// Loads the recent history for the center and the history screen, and
/// hands out blank templates.
class DataCenterCubit extends Cubit<DataCenterState> {
  /// Creates the cubit.
  DataCenterCubit({
    required ListDataExchangeHistory history,
    required BuildTemplate template,
    required DataFileGateway files,
  }) : _history = history,
       _template = template,
       _files = files,
       super(const DataCenterState());

  final ListDataExchangeHistory _history;
  final BuildTemplate _template;
  final DataFileGateway _files;

  /// Loads the newest imports and exports.
  Future<void> load() async {
    emit(const DataCenterState());
    final imports = await _history(HistoryKind.import, limit: 100);
    final exports = await _history(HistoryKind.export, limit: 100);
    final i = imports.valueOrNull;
    final e = exports.valueOrNull;
    if (i == null || e == null) {
      emit(
        DataCenterState(
          loading: false,
          error: (imports.failureOrNull ?? exports.failureOrNull)!.message,
        ),
      );
      return;
    }
    emit(DataCenterState(loading: false, imports: i, exports: e));
  }

  /// Hands out the blank template of [datasetId].
  Future<void> downloadTemplate(
    String datasetId,
    ExportFormat format, {
    required bool share,
  }) async {
    final built = _template(datasetId, format);
    final t = built.valueOrNull;
    if (t == null) {
      emit(
        DataCenterState(
          loading: false,
          imports: state.imports,
          exports: state.exports,
          error: built.failureOrNull!.message,
        ),
      );
      return;
    }
    try {
      await _files.deliver(
        fileName: t.$1,
        bytes: Uint8List.fromList(t.$3),
        mimeType: t.$2,
        share: share,
      );
    } on Object {
      emit(
        DataCenterState(
          loading: false,
          imports: state.imports,
          exports: state.exports,
          error: 'The template could not be saved.',
        ),
      );
    }
  }

  /// Delivers the stored error report of an import as CSV.
  Future<void> shareReport(HistoryEntry entry) async {
    final report = entry.report;
    if (report == null) {
      return;
    }
    try {
      await _files.deliver(
        fileName: 'import_errors_${entry.id}.csv',
        bytes: Uint8List.fromList(utf8.encode(report)),
        mimeType: 'text/csv',
        share: true,
      );
    } on Object {
      // The user can try again; nothing was changed.
    }
  }
}
