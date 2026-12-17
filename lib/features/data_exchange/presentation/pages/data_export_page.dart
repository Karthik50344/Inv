import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:inventrix/features/data_exchange/domain/entities/dataset_spec.dart';
import 'package:inventrix/features/data_exchange/domain/entities/export_models.dart';
import 'package:inventrix/features/data_exchange/domain/services/dataset_registry.dart';
import 'package:inventrix/features/data_exchange/presentation/bloc/data_export_cubit.dart';
import 'package:inventrix/shared/presentation/widgets/app_content_width.dart';
import 'package:material_ui/material_ui.dart';

/// The guided export: datasets, records, columns, format, review.
class DataExportPage extends StatelessWidget {
  /// Creates the page.
  const DataExportPage({required this.registry, super.key});

  /// The datasets that can be exported.
  final DatasetRegistry registry;

  static const Map<ExportStep, String> _titles = {
    ExportStep.datasets: 'Select data',
    ExportStep.records: 'Select records',
    ExportStep.columns: 'Select columns',
    ExportStep.format: 'Choose a format',
    ExportStep.review: 'Review and export',
  };

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<DataExportCubit, DataExportState>(
      listenWhen: (a, b) =>
          (b.error != null && a.error != b.error) ||
          (b.message != null && a.message != b.message),
      listener: (context, state) => ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(state.error ?? state.message!))),
      builder: (context, state) {
        final cubit = context.read<DataExportCubit>();
        final last = state.step == ExportStep.review;
        return Scaffold(
          appBar: AppBar(
            title: Text(
              'Step ${state.step.index + 1} of ${ExportStep.values.length}: '
              '${_titles[state.step]}',
            ),
          ),
          body: AppContentWidth(
            child: Column(
              children: [
                if (state.busy) const LinearProgressIndicator(),
                Expanded(child: _body(context, state, cubit)),
                SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Row(
                      children: [
                        if (state.step != ExportStep.datasets)
                          OutlinedButton(
                            key: const Key('export_back'),
                            onPressed: state.busy ? null : cubit.back,
                            child: const Text('Back'),
                          ),
                        const Spacer(),
                        if (!last)
                          FilledButton(
                            key: const Key('export_next'),
                            onPressed: state.busy ? null : cubit.next,
                            child: const Text('Next'),
                          )
                        else if (state.result == null)
                          FilledButton.icon(
                            key: const Key('export_run'),
                            onPressed: state.busy ? null : cubit.export,
                            icon: const Icon(Icons.upload_file_outlined),
                            label: const Text('Export'),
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

  Widget _body(
    BuildContext context,
    DataExportState state,
    DataExportCubit cubit,
  ) {
    switch (state.step) {
      case ExportStep.datasets:
        return ListView(
          children: [
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text(
                'Choose what to export. Each file also holds the id of every '
                'record, so it can be imported again.',
              ),
            ),
            for (final a in registry.adapters)
              CheckboxListTile(
                key: Key('export_dataset_${a.spec.id}'),
                value: state.selected.contains(a.spec.id),
                onChanged: (_) => cubit.toggleDataset(a.spec.id),
                title: Text(a.spec.label),
                subtitle: Text(a.spec.description),
              ),
          ],
        );
      case ExportStep.records:
        return ListView(
          children: [
            for (final id in state.selected)
              _RecordsSection(id: id, registry: registry),
          ],
        );
      case ExportStep.columns:
        return ListView(
          children: [
            for (final id in state.selected)
              _ColumnsSection(spec: registry.byId(id)!.spec),
          ],
        );
      case ExportStep.format:
        return ListView(
          children: [
            RadioListTile<ExportFormat>(
              key: const Key('export_format_xlsx'),
              value: ExportFormat.xlsx,
              groupValue: state.format,
              onChanged: (v) => cubit.setFormat(v!),
              title: const Text('Excel workbook (.xlsx)'),
              subtitle: const Text(
                'One file, one sheet per dataset. Money stays exact.',
              ),
            ),
            RadioListTile<ExportFormat>(
              key: const Key('export_format_csv'),
              value: ExportFormat.csv,
              groupValue: state.format,
              onChanged: (v) => cubit.setFormat(v!),
              title: const Text('CSV (.csv)'),
              subtitle: Text(
                state.selected.length > 1
                    ? 'Several datasets: a ZIP with one CSV per dataset.'
                    : 'A UTF-8 text file; opens in Excel with Tamil and '
                          'other scripts intact.',
              ),
            ),
          ],
        );
      case ExportStep.review:
        final file = state.result;
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            for (final id in state.selected)
              Card(
                child: ListTile(
                  title: Text(registry.byId(id)!.spec.label),
                  subtitle: Text(
                    '${state.countOf(id)} record(s), '
                    '${_columnCount(state, id)} column(s) + id',
                  ),
                ),
              ),
            Text(
              'Format: ${state.format == ExportFormat.xlsx
                  ? 'Excel (.xlsx)'
                  : state.selected.length > 1
                  ? 'CSV files in a ZIP'
                  : 'CSV'}',
            ),
            if (file != null) ...[
              const Divider(height: 32),
              Text(
                'Export ready',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              Text('${file.fileName} - ${file.totalRecords} record(s)'),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                children: [
                  FilledButton.icon(
                    key: const Key('export_share'),
                    onPressed: state.busy
                        ? null
                        : () => cubit.deliver(share: true),
                    icon: const Icon(Icons.ios_share),
                    label: const Text('Share'),
                  ),
                  OutlinedButton.icon(
                    key: const Key('export_save'),
                    onPressed: state.busy
                        ? null
                        : () => cubit.deliver(share: false),
                    icon: const Icon(Icons.save_alt),
                    label: const Text('Save to device'),
                  ),
                ],
              ),
            ],
          ],
        );
    }
  }

  int _columnCount(DataExportState state, String id) {
    final spec = registry.byId(id)!.spec;
    return state.columns[id]?.length ??
        spec.fields.where((f) => !f.technical).length;
  }
}

class _RecordsSection extends StatelessWidget {
  const _RecordsSection({required this.id, required this.registry});

  final String id;
  final DatasetRegistry registry;

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<DataExportCubit>();
    return BlocBuilder<DataExportCubit, DataExportState>(
      builder: (context, state) {
        final spec = registry.byId(id)!.spec;
        final shown = state.matching(id);
        final chosen = state.ids[id];
        final count = state.countOf(id);
        return ExpansionTile(
          key: Key('export_records_$id'),
          initiallyExpanded: state.selected.length == 1,
          title: Text(spec.label),
          subtitle: Text(
            chosen == null
                ? 'All matching records ($count)'
                : '$count of ${shown.length} selected',
          ),
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: TextField(
                key: Key('export_search_$id'),
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search),
                  labelText: 'Search',
                ),
                onChanged: (t) => cubit.setQuery(id, t),
              ),
            ),
            Wrap(
              spacing: 8,
              children: [
                for (final s in RecordStatus.values)
                  ChoiceChip(
                    key: Key('export_status_${id}_${s.name}'),
                    label: Text(switch (s) {
                      RecordStatus.all => 'All',
                      RecordStatus.active => 'Active',
                      RecordStatus.archived => 'Inactive',
                    }),
                    selected: (state.status[id] ?? RecordStatus.all) == s,
                    onSelected: (_) => cubit.setStatus(id, s),
                  ),
              ],
            ),
            Wrap(
              spacing: 8,
              children: [
                TextButton(
                  key: Key('export_all_$id'),
                  onPressed: () => cubit.useAllMatching(id),
                  child: const Text('All matching'),
                ),
                TextButton(
                  key: Key('export_selectall_$id'),
                  onPressed: () => cubit.selectAllMatching(id),
                  child: const Text('Select all'),
                ),
                TextButton(
                  key: Key('export_clear_$id'),
                  onPressed: () => cubit.clearSelection(id),
                  child: const Text('Clear selection'),
                ),
              ],
            ),
            for (final r in shown.take(200))
              CheckboxListTile(
                key: Key('export_record_${id}_${r.id}'),
                dense: true,
                value: chosen == null || chosen.contains(r.id),
                onChanged: (_) => cubit.toggleRecord(id, r.id),
                title: Text(r.values[spec.titleField] ?? r.id),
                subtitle: Text(r.archived ? 'Inactive' : 'Active'),
              ),
            if (shown.length > 200)
              Padding(
                padding: const EdgeInsets.all(12),
                child: Text(
                  'Showing the first 200 of ${shown.length}. Use search to '
                  'narrow the list, or "All matching".',
                ),
              ),
          ],
        );
      },
    );
  }
}

class _ColumnsSection extends StatelessWidget {
  const _ColumnsSection({required this.spec});

  final DatasetSpec spec;

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<DataExportCubit>();
    return BlocBuilder<DataExportCubit, DataExportState>(
      builder: (context, state) {
        final chosen =
            state.columns[spec.id] ??
            {
              for (final f in spec.fields)
                if (!f.technical) f.key,
            };
        return Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(spec.label, style: Theme.of(context).textTheme.titleMedium),
              const Text(
                'The id column is always included so the file can be '
                'imported again.',
              ),
              Wrap(
                spacing: 8,
                children: [
                  for (final f in spec.fields)
                    if (!f.technical)
                      FilterChip(
                        key: Key('export_col_${spec.id}_${f.key}'),
                        label: Text(f.label),
                        selected: chosen.contains(f.key),
                        onSelected: (_) => cubit.toggleColumn(spec.id, f.key),
                      ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}
