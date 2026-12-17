import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:inventrix/app/router/route_paths.dart';
import 'package:inventrix/features/data_exchange/domain/entities/import_models.dart';
import 'package:inventrix/features/data_exchange/domain/services/dataset_registry.dart';
import 'package:inventrix/features/data_exchange/presentation/bloc/data_import_cubit.dart';
import 'package:inventrix/shared/presentation/widgets/app_content_width.dart';
import 'package:material_ui/material_ui.dart';

/// The guided import: file, dataset / sheet, column mapping, mode, row
/// preview and selection, confirmation and result. Nothing is written until
/// the user confirms on the last review step.
class DataImportPage extends StatelessWidget {
  /// Creates the page.
  const DataImportPage({required this.registry, super.key});

  /// The datasets that can be imported.
  final DatasetRegistry registry;

  static const Map<ImportStep, String> _titles = {
    ImportStep.file: 'Choose the file',
    ImportStep.dataset: 'What is in the file?',
    ImportStep.mapping: 'Match the columns',
    ImportStep.mode: 'What should the import do?',
    ImportStep.rows: 'Review the changes',
    ImportStep.result: 'Import finished',
  };

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<DataImportCubit, DataImportState>(
      listenWhen: (a, b) =>
          (b.error != null && a.error != b.error) ||
          (b.message != null && a.message != b.message),
      listener: (context, state) => ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(state.error ?? state.message!))),
      builder: (context, state) {
        final cubit = context.read<DataImportCubit>();
        return Scaffold(
          appBar: AppBar(title: Text(_titles[state.step]!)),
          body: AppContentWidth(
            child: Column(
              children: [
                if (state.busy) const LinearProgressIndicator(),
                Expanded(child: _body(context, state, cubit)),
                if (state.step != ImportStep.file &&
                    state.step != ImportStep.result)
                  SafeArea(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Row(
                        children: [
                          OutlinedButton(
                            key: const Key('import_back'),
                            onPressed: state.busy ? null : cubit.back,
                            child: const Text('Back'),
                          ),
                          const Spacer(),
                          if (state.step == ImportStep.rows)
                            FilledButton(
                              key: const Key('import_commit'),
                              onPressed: state.busy || state.selectedCount == 0
                                  ? null
                                  : () => _confirm(context, state, cubit),
                              child: Text(
                                'Import ${state.selectedCount} row(s)',
                              ),
                            )
                          else
                            FilledButton(
                              key: const Key('import_next'),
                              onPressed: state.busy ? null : cubit.next,
                              child: Text(
                                state.step == ImportStep.mode
                                    ? 'Preview changes'
                                    : 'Next',
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _confirm(
    BuildContext context,
    DataImportState state,
    DataImportCubit cubit,
  ) async {
    final plan = state.plan!;
    final selected = [
      for (final r in plan.rows)
        if (r.committable && state.selectedRows.contains(r.rowNumber)) r,
    ];
    final creates = selected.where((r) => r.action == RowAction.create).length;
    final updates = selected.length - creates;
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Import these changes?'),
        content: Text(
          '$creates new record(s) will be added and $updates existing '
          'record(s) will be changed.\n\nIt is all or nothing: if any row '
          'fails, nothing is imported. Stock, balances and past invoices are '
          'never changed by an import.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const Key('import_confirm'),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Import'),
          ),
        ],
      ),
    );
    if (ok ?? false) {
      await cubit.commit();
    }
  }

  Widget _body(
    BuildContext context,
    DataImportState state,
    DataImportCubit cubit,
  ) {
    switch (state.step) {
      case ImportStep.file:
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const Text(
              'Choose a .csv, .xlsx or .zip file (up to 10 MB and 5,000 rows). '
              'Formulas are never run and macros are refused. Use a blank '
              'template from the Import & Export Center, or a file you '
              'exported from Inventrix.',
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              key: const Key('import_pick'),
              onPressed: state.busy ? null : cubit.pickFile,
              icon: const Icon(Icons.folder_open),
              label: const Text('Choose file'),
            ),
          ],
        );
      case ImportStep.dataset:
        final file = state.file!;
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(file.fileName, style: Theme.of(context).textTheme.titleMedium),
            for (final w in file.sheets.expand((s) => s.warnings))
              Text(
                w,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            if (file.sheets.length > 1) ...[
              const SizedBox(height: 12),
              const Text('Sheets in this file (choose the one to import):'),
              for (var i = 0; i < file.sheets.length; i++)
                RadioListTile<int>(
                  key: Key('import_sheet_$i'),
                  value: i,
                  groupValue: state.sheetIndex,
                  onChanged: (v) => cubit.selectSheet(v!),
                  title: Text(file.sheets[i].name),
                  subtitle: Text('${file.sheets[i].rows.length} row(s)'),
                ),
            ],
            const SizedBox(height: 12),
            const Text('This data is:'),
            for (final a in registry.adapters.where((a) => !a.spec.exportOnly))
              RadioListTile<String>(
                key: Key('import_dataset_${a.spec.id}'),
                value: a.spec.id,
                groupValue: state.datasetId,
                onChanged: (v) => cubit.selectDataset(v!),
                title: Text(a.spec.label),
                subtitle: Text(
                  a.spec.dependsOn.isEmpty
                      ? a.spec.description
                      : '${a.spec.description} Import '
                            '${a.spec.dependsOn.join(' and ')} first if '
                            'they are new.',
                ),
              ),
          ],
        );
      case ImportStep.mapping:
        final spec = registry.byId(state.datasetId!)!.spec;
        final headers = state.table!.headers;
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const Text(
              'Each Inventrix field takes its value from one column of the '
              'file. A field without a column is never changed.',
            ),
            for (final f in spec.fields)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    Expanded(
                      flex: 3,
                      child: Text(
                        '${f.label}${f.required ? ' *' : ''}'
                        '${!f.importable && !f.technical ? ' (reference only)' : ''}',
                      ),
                    ),
                    Expanded(
                      flex: 4,
                      child: DropdownButton<int?>(
                        key: Key('import_map_${f.key}'),
                        isExpanded: true,
                        value: state.mapping.columns[f.key],
                        items: [
                          const DropdownMenuItem<int?>(
                            value: null,
                            child: Text('- not mapped -'),
                          ),
                          for (var i = 0; i < headers.length; i++)
                            DropdownMenuItem<int?>(
                              value: i,
                              child: Text(
                                headers[i].isEmpty
                                    ? 'Column ${i + 1}'
                                    : headers[i],
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                        ],
                        onChanged: (v) => cubit.setMapping(f.key, v),
                      ),
                    ),
                    Icon(
                      state.mapping.has(f.key)
                          ? Icons.check_circle_outline
                          : (f.required
                                ? Icons.error_outline
                                : Icons.remove_circle_outline),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 8),
            const Text('* required to create new records'),
          ],
        );
      case ImportStep.mode:
        return ListView(
          children: [
            for (final m in ImportMode.values)
              RadioListTile<ImportMode>(
                key: Key('import_mode_${m.name}'),
                value: m,
                groupValue: state.mode,
                onChanged: (v) => cubit.setMode(v!),
                title: Text(switch (m) {
                  ImportMode.addOnly => 'Add new records only',
                  ImportMode.updateOnly => 'Update existing records only',
                  ImportMode.addAndUpdate =>
                    'Add new and update existing (recommended)',
                }),
                subtitle: Text(switch (m) {
                  ImportMode.addOnly =>
                    'Records that already exist are skipped and never '
                        'overwritten.',
                  ImportMode.updateOnly =>
                    'Records that do not exist are skipped. Empty cells keep '
                        'the current value.',
                  ImportMode.addAndUpdate =>
                    'New rows are added, matching rows are updated. Other '
                        'records are left alone.',
                }),
              ),
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text(
                'Nothing is deleted. To clear a value, write [clear] in its '
                'cell; an empty cell never erases anything.',
              ),
            ),
          ],
        );
      case ImportStep.rows:
        return _RowsView(state: state, cubit: cubit);
      case ImportStep.result:
        final o = state.outcome!;
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const Icon(Icons.check_circle_outline, size: 48),
            const SizedBox(height: 8),
            Text(
              'Import completed',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 8),
            Text(
              'Added: ${o.inserted}',
              key: const Key('import_result_inserted'),
            ),
            Text(
              'Updated: ${o.updated}',
              key: const Key('import_result_updated'),
            ),
            Text('Skipped: ${o.skipped}'),
            Text('Failed rows: ${o.failed}'),
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              children: [
                FilledButton(
                  key: const Key('import_done'),
                  onPressed: () => context.pop(),
                  child: const Text('Done'),
                ),
                OutlinedButton(
                  onPressed: () => context.push(RoutePaths.dataHistory),
                  child: const Text('View history'),
                ),
                if (state.plan != null && state.plan!.allIssues.isNotEmpty)
                  OutlinedButton(
                    onPressed: cubit.shareErrorReport,
                    child: const Text('Error report'),
                  ),
              ],
            ),
          ],
        );
    }
  }
}

class _RowsView extends StatelessWidget {
  const _RowsView({required this.state, required this.cubit});

  final DataImportState state;
  final DataImportCubit cubit;

  @override
  Widget build(BuildContext context) {
    final plan = state.plan!;
    final rows = state.visibleRows;
    Widget stat(String label, int n) => Chip(label: Text('$label: $n'));
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        Wrap(
          spacing: 6,
          children: [
            stat('File rows', plan.totalRows),
            stat('Valid', plan.valid),
            stat('New', plan.creates),
            stat('Updates', plan.updates),
            stat('Unchanged', plan.unchanged),
            stat('Invalid', plan.invalid),
            stat('Skipped', plan.skipped),
          ],
        ),
        for (final i in plan.fileIssues)
          ListTile(
            dense: true,
            leading: Icon(
              i.severity == IssueSeverity.error
                  ? Icons.error_outline
                  : Icons.info_outline,
            ),
            title: Text(i.message),
            subtitle: i.suggestion == null ? null : Text(i.suggestion!),
          ),
        if (plan.allIssues.isNotEmpty)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              key: const Key('import_error_report'),
              onPressed: cubit.shareErrorReport,
              icon: const Icon(Icons.ios_share),
              label: const Text('Error report (CSV)'),
            ),
          ),
        TextField(
          key: const Key('import_search'),
          decoration: const InputDecoration(
            prefixIcon: Icon(Icons.search),
            labelText: 'Search rows',
          ),
          onChanged: cubit.setQuery,
        ),
        Wrap(
          spacing: 6,
          children: [
            for (final f in RowFilterKind.values)
              ChoiceChip(
                key: Key('import_filter_${f.name}'),
                label: Text(switch (f) {
                  RowFilterKind.all => 'All',
                  RowFilterKind.create => 'New',
                  RowFilterKind.update => 'Updates',
                  RowFilterKind.invalid => 'Invalid',
                  RowFilterKind.other => 'Skipped / unchanged',
                }),
                selected: state.filter == f,
                onSelected: (_) => cubit.setFilter(f),
              ),
          ],
        ),
        Wrap(
          spacing: 6,
          children: [
            TextButton(
              key: const Key('import_select_shown'),
              onPressed: cubit.selectShown,
              child: const Text('Select shown'),
            ),
            TextButton(
              key: const Key('import_clear_shown'),
              onPressed: cubit.clearShown,
              child: const Text('Clear shown'),
            ),
          ],
        ),
        for (final r in rows) _RowTile(row: r, state: state, cubit: cubit),
      ],
    );
  }
}

class _RowTile extends StatelessWidget {
  const _RowTile({required this.row, required this.state, required this.cubit});

  final PlannedRow row;
  final DataImportState state;
  final DataImportCubit cubit;

  String get _label => switch (row.action) {
    RowAction.create => 'Create',
    RowAction.update => 'Update',
    RowAction.unchanged => 'Unchanged',
    RowAction.skip => 'Skipped',
    RowAction.invalid => 'Invalid',
  };

  @override
  Widget build(BuildContext context) {
    final problems = row.issues;
    return Card(
      child: ExpansionTile(
        key: Key('import_row_${row.rowNumber}'),
        leading: Checkbox(
          key: Key('import_check_${row.rowNumber}'),
          value: state.selectedRows.contains(row.rowNumber),
          onChanged: row.committable
              ? (_) => cubit.toggleRow(row.rowNumber)
              : null,
        ),
        title: Text('Row ${row.rowNumber}: ${row.title}'),
        subtitle: Text(_label, key: Key('import_action_${row.rowNumber}')),
        children: [
          for (final c in row.changes)
            ListTile(
              dense: true,
              title: Text(c.label),
              subtitle: Text(
                '${c.before.isEmpty ? '(empty)' : c.before}  ->  '
                '${c.after.isEmpty ? '(empty)' : c.after}',
              ),
            ),
          for (final i in problems)
            ListTile(
              dense: true,
              leading: Icon(
                i.severity == IssueSeverity.error
                    ? Icons.error_outline
                    : Icons.info_outline,
              ),
              title: Text(i.message),
              subtitle: i.suggestion == null ? null : Text(i.suggestion!),
            ),
          if (row.action == RowAction.create)
            ListTile(
              dense: true,
              title: Text(
                [
                  for (final e in row.values.entries)
                    if (e.value.isNotEmpty &&
                        e.key != 'status' &&
                        e.key != 'currency')
                      '${e.key}: ${e.value}',
                ].join(', '),
              ),
            ),
        ],
      ),
    );
  }
}
