import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:inventrix/app/router/route_paths.dart';
import 'package:inventrix/features/data_exchange/domain/entities/export_models.dart';
import 'package:inventrix/features/data_exchange/interchange/domain/package/package_models.dart';
import 'package:inventrix/features/data_exchange/interchange/domain/schema/interchange_modules.dart';
import 'package:inventrix/features/data_exchange/interchange/presentation/bloc/interchange_cubit.dart';
import 'package:inventrix/shared/presentation/widgets/app_content_width.dart';
import 'package:material_ui/material_ui.dart';

/// Import & Export: choose an operation, then a module. No column choice and
/// no field mapping: every module is exported and imported as a complete,
/// self-describing package.
class InterchangePage extends StatelessWidget {
  /// Creates the page.
  const InterchangePage({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<InterchangeCubit, InterchangeState>(
      listenWhen: (a, b) =>
          (b.error != null && a.error != b.error) ||
          (b.message != null && a.message != b.message),
      listener: (context, state) {
        final text = state.error ?? state.message;
        if (text != null) {
          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(SnackBar(content: Text(text)));
        }
      },
      builder: (context, state) {
        final home = state.view == InterchangeView.home;
        return PopScope(
          canPop: home,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) {
              context.read<InterchangeCubit>().backToHome();
            }
          },
          child: Scaffold(
            appBar: AppBar(
              title: const Text('Import & Export'),
              actions: [
                if (home)
                  IconButton(
                    key: const Key('interchange_history'),
                    tooltip: 'History',
                    icon: const Icon(Icons.history),
                    onPressed: () => context.push(RoutePaths.dataHistory),
                  ),
              ],
            ),
            body: AppContentWidth(
              child: Stack(
                children: [
                  switch (state.view) {
                    InterchangeView.home => _Home(state: state),
                    InterchangeView.importReview => _Review(state: state),
                    InterchangeView.importDone => _Done(state: state),
                  },
                  if (state.busy) _BusyOverlay(state: state),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _Home extends StatelessWidget {
  const _Home({required this.state});

  final InterchangeState state;

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<InterchangeCubit>();
    final theme = Theme.of(context);
    final exporting = state.operation == Operation.export;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          'Manage and transfer your complete business data.',
          style: theme.textTheme.bodyLarge,
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: _OperationCard(
                key: const Key('operation_export'),
                icon: Icons.file_download_outlined,
                title: 'Export Data',
                subtitle: 'Save a complete module with all related data.',
                selected: exporting,
                onTap: () => cubit.selectOperation(Operation.export),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _OperationCard(
                key: const Key('operation_import'),
                icon: Icons.file_upload_outlined,
                title: 'Import Data',
                subtitle: 'Restore a module from an Inventrix file.',
                selected: !exporting,
                onTap: () => cubit.selectOperation(Operation.import),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        if (exporting) ...[
          Text('File format', style: theme.textTheme.titleSmall),
          const SizedBox(height: 8),
          SegmentedButton<ExportFormat>(
            key: const Key('export_format'),
            segments: const [
              ButtonSegment(
                value: ExportFormat.xlsx,
                icon: Icon(Icons.table_chart_outlined),
                label: Text('Excel (XLSX)'),
              ),
              ButtonSegment(
                value: ExportFormat.csv,
                icon: Icon(Icons.folder_zip_outlined),
                label: Text('CSV (ZIP)'),
              ),
            ],
            selected: {state.format},
            onSelectionChanged: (s) => cubit.selectFormat(s.first),
          ),
          const SizedBox(height: 4),
          Text(
            state.format == ExportFormat.xlsx
                ? 'One workbook with one sheet per dataset.'
                : 'One CSV file per dataset plus a manifest, in one ZIP.',
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: 16),
          for (final m in kInterchangeModules)
            _ModuleCard(module: m, state: state),
        ] else ...[
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Import a file', style: theme.textTheme.titleMedium),
                  const SizedBox(height: 8),
                  const Text(
                    'Choose an Excel workbook, a CSV ZIP package or a single '
                    'CSV file exported by Inventrix. The module, sheets and '
                    'columns are detected automatically and everything is '
                    'checked before anything is written.',
                  ),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    key: const Key('import_pick_file'),
                    onPressed: state.busy ? null : cubit.pickAndValidate,
                    icon: const Icon(Icons.folder_open_outlined),
                    label: const Text('Select file'),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Text('Supported modules', style: theme.textTheme.titleSmall),
          const SizedBox(height: 4),
          for (final m in kInterchangeModules)
            ListTile(
              dense: true,
              leading: const Icon(Icons.check_circle_outline),
              title: Text(m.label),
              subtitle: Text(m.sheets.map((s) => s.sheet).join(', ')),
            ),
        ],
        const Divider(height: 32),
        ListTile(
          key: const Key('interchange_simple'),
          leading: const Icon(Icons.tune_outlined),
          title: const Text('Simple import / export'),
          subtitle: const Text(
            'Spreadsheet templates for products, customers and other '
            'master data, matched by name.',
          ),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => context.push(RoutePaths.dataSimple),
        ),
      ],
    );
  }
}

class _OperationCard extends StatelessWidget {
  const _OperationCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
    super.key,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      color: selected ? scheme.primaryContainer : null,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: selected ? scheme.primary : scheme.outlineVariant,
          width: selected ? 2 : 1,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, size: 28),
              const SizedBox(height: 8),
              Text(title, style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 4),
              Text(subtitle, style: Theme.of(context).textTheme.bodySmall),
            ],
          ),
        ),
      ),
    );
  }
}

class _ModuleCard extends StatelessWidget {
  const _ModuleCard({required this.module, required this.state});

  final ModuleDef module;
  final InterchangeState state;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final counts = state.counts[module.id] ?? const <String, int>{};
    final total = counts.values.fold(0, (a, b) => a + b);
    return Card(
      key: Key('module_${module.id}'),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(module.label, style: theme.textTheme.titleMedium),
                ),
                Text(
                  state.loading ? '...' : '$total records',
                  style: theme.textTheme.labelMedium,
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(module.description),
            const SizedBox(height: 4),
            Text(
              state.lastExports[module.id] == null
                  ? 'Never exported'
                  : 'Last export: ${_when(state.lastExports[module.id]!)}',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                for (final s in module.sheets)
                  Chip(
                    visualDensity: VisualDensity.compact,
                    label: Text(
                      counts.containsKey(s.sheet)
                          ? '${s.sheet} (${counts[s.sheet]})'
                          : s.sheet,
                    ),
                  ),
              ],
            ),
            for (final n in module.notes)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(n, style: theme.textTheme.bodySmall),
              ),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton.icon(
                  key: Key('template_${module.id}'),
                  onPressed: state.busy
                      ? null
                      : () => context.read<InterchangeCubit>().exportTemplate(
                          module,
                          share: false,
                        ),
                  icon: const Icon(Icons.note_add_outlined),
                  label: const Text('Template'),
                ),
                TextButton.icon(
                  key: Key('share_${module.id}'),
                  onPressed: state.busy
                      ? null
                      : () => context.read<InterchangeCubit>().export(
                          module,
                          share: true,
                        ),
                  icon: const Icon(Icons.share_outlined),
                  label: const Text('Share'),
                ),
                const SizedBox(width: 8),
                FilledButton.icon(
                  key: Key('export_${module.id}'),
                  onPressed: state.busy
                      ? null
                      : () => context.read<InterchangeCubit>().export(
                          module,
                          share: false,
                        ),
                  icon: const Icon(Icons.save_alt_outlined),
                  label: const Text('Export'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _BusyOverlay extends StatelessWidget {
  const _BusyOverlay({required this.state});

  final InterchangeState state;

  @override
  Widget build(BuildContext context) {
    return Positioned.fill(
      child: ColoredBox(
        color: Colors.black54,
        child: Center(
          child: Card(
            margin: const EdgeInsets.all(32),
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(state.progressLabel ?? 'Working'),
                  const SizedBox(height: 12),
                  LinearProgressIndicator(value: state.progress),
                  const SizedBox(height: 12),
                  if (state.progress != null)
                    TextButton(
                      key: const Key('interchange_cancel'),
                      onPressed: context.read<InterchangeCubit>().cancel,
                      child: const Text('Cancel'),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Review extends StatelessWidget {
  const _Review({required this.state});

  final InterchangeState state;

  @override
  Widget build(BuildContext context) {
    final preview = state.preview;
    if (preview == null) {
      return const SizedBox.shrink();
    }
    final cubit = context.read<InterchangeCubit>();
    final theme = Theme.of(context);
    final module = interchangeModule(preview.moduleId);
    final master = module?.kind == ModuleKind.master;
    final errors = preview.errors;
    final warnings = preview.warnings;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          child: ListTile(
            leading: Icon(
              preview.canImport
                  ? Icons.check_circle_outline
                  : Icons.error_outline,
              color: preview.canImport
                  ? theme.colorScheme.primary
                  : theme.colorScheme.error,
            ),
            title: Text(
              preview.canImport
                  ? 'Ready to import: ${preview.moduleLabel}'
                  : 'This file cannot be imported',
            ),
            subtitle: Text(
              '${preview.fileName}\n'
              'Schema version ${preview.schemaVersion} - '
              '${preview.totalRows} records - ${errors.length} error(s), '
              '${warnings.length} warning(s)',
            ),
            isThreeLine: true,
          ),
        ),
        if (preview.sheets.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text('Detected sheets', style: theme.textTheme.titleSmall),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: DataTable(
              columnSpacing: 20,
              columns: const [
                DataColumn(label: Text('Sheet')),
                DataColumn(label: Text('Records'), numeric: true),
                DataColumn(label: Text('Valid'), numeric: true),
                DataColumn(label: Text('Invalid'), numeric: true),
                DataColumn(label: Text('Existing'), numeric: true),
                DataColumn(label: Text('New'), numeric: true),
                DataColumn(label: Text('Update'), numeric: true),
              ],
              rows: [
                for (final s in preview.sheets)
                  DataRow(
                    cells: [
                      DataCell(Text(s.sheet)),
                      DataCell(Text('${s.total}')),
                      DataCell(Text('${s.valid}')),
                      DataCell(Text('${s.invalid}')),
                      DataCell(Text('${s.existing}')),
                      DataCell(Text('${s.toInsert}')),
                      DataCell(Text('${s.toUpdate}')),
                    ],
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              'Written in this order: ${preview.importOrder.join(' > ')}',
              style: theme.textTheme.bodySmall,
            ),
          ),
        ],
        const SizedBox(height: 12),
        if (master) ...[
          Text('If a record already exists', style: theme.textTheme.titleSmall),
          const SizedBox(height: 8),
          SegmentedButton<ImportMode>(
            key: const Key('import_mode'),
            segments: const [
              ButtonSegment(
                value: ImportMode.insertNew,
                label: Text('Keep existing'),
              ),
              ButtonSegment(
                value: ImportMode.upsert,
                label: Text('Update existing'),
              ),
            ],
            selected: {state.mode},
            onSelectionChanged: (s) => cubit.selectMode(s.first),
          ),
          const SizedBox(height: 4),
          Text(
            state.mode == ImportMode.insertNew
                ? 'Only new records are added. Nothing existing is changed.'
                : 'New records are added and existing ones (same id) are '
                      'overwritten with the file values.',
            style: theme.textTheme.bodySmall,
          ),
        ] else
          Text(
            'Historical records are restored exactly as exported and only '
            'when they do not exist yet. Existing posted records are never '
            'changed, and no stock, payment or posting is re-run.',
            style: theme.textTheme.bodySmall,
          ),
        if (errors.isNotEmpty) ...[
          const SizedBox(height: 16),
          Text('Errors', style: theme.textTheme.titleSmall),
          for (final i in errors.take(100)) _IssueTile(issue: i),
          if (errors.length > 100)
            Text(
              '... and ${errors.length - 100} more. Save the report to see '
              'all of them.',
            ),
        ],
        if (warnings.isNotEmpty) ...[
          const SizedBox(height: 16),
          Text('Warnings', style: theme.textTheme.titleSmall),
          for (final i in warnings.take(50)) _IssueTile(issue: i),
        ],
        const SizedBox(height: 16),
        Wrap(
          spacing: 12,
          runSpacing: 8,
          children: [
            OutlinedButton.icon(
              key: const Key('import_report'),
              onPressed: cubit.saveReport,
              icon: const Icon(Icons.description_outlined),
              label: const Text('Download validation report'),
            ),
            OutlinedButton(
              key: const Key('import_cancel'),
              onPressed: cubit.backToHome,
              child: const Text('Cancel'),
            ),
            FilledButton.icon(
              key: const Key('import_confirm'),
              onPressed: preview.canImport && !state.busy
                  ? cubit.confirmImport
                  : null,
              icon: const Icon(Icons.file_upload_outlined),
              label: const Text('Import'),
            ),
          ],
        ),
      ],
    );
  }
}

class _IssueTile extends StatelessWidget {
  const _IssueTile({required this.issue});

  final ImportIssue issue;

  @override
  Widget build(BuildContext context) {
    final where = [
      if (issue.sheet != null) issue.sheet!,
      if (issue.row != null) 'row ${issue.row}',
      if (issue.column != null) issue.column!,
    ].join(' / ');
    return ListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      leading: Icon(
        issue.isError ? Icons.error_outline : Icons.warning_amber_outlined,
        color: issue.isError
            ? Theme.of(context).colorScheme.error
            : Theme.of(context).colorScheme.tertiary,
      ),
      title: Text(issue.message),
      subtitle: where.isEmpty && issue.value == null
          ? null
          : Text(
              [
                if (where.isNotEmpty) where,
                if (issue.value != null && issue.value!.isNotEmpty)
                  'value: "${issue.value}"',
              ].join('\n'),
            ),
    );
  }
}

class _Done extends StatelessWidget {
  const _Done({required this.state});

  final InterchangeState state;

  @override
  Widget build(BuildContext context) {
    final s = state.summary;
    final cubit = context.read<InterchangeCubit>();
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          child: ListTile(
            leading: Icon(
              Icons.check_circle_outline,
              color: Theme.of(context).colorScheme.primary,
            ),
            title: Text('${s?.moduleLabel ?? 'Import'} imported'),
            subtitle: Text(
              '${s?.inserted ?? 0} added, ${s?.updated ?? 0} updated, '
              '${s?.unchanged ?? 0} left as they were.',
            ),
          ),
        ),
        for (final o in s?.outcomes ?? const <TableOutcome>[])
          ListTile(
            dense: true,
            title: Text(o.sheet),
            trailing: Text('+${o.inserted}  ~${o.updated}  =${o.unchanged}'),
          ),
        const SizedBox(height: 16),
        FilledButton(
          key: const Key('import_done'),
          onPressed: cubit.backToHome,
          child: const Text('Done'),
        ),
      ],
    );
  }
}

String _when(DateTime time) {
  final t = time.toLocal();
  String two(int v) => v.toString().padLeft(2, '0');
  return '${t.year}-${two(t.month)}-${two(t.day)} ${two(t.hour)}:${two(t.minute)}';
}
