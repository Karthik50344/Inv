import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:inventrix/app/router/route_paths.dart';
import 'package:inventrix/features/data_exchange/domain/entities/dataset_spec.dart';
import 'package:inventrix/features/data_exchange/domain/entities/export_models.dart';
import 'package:inventrix/features/data_exchange/domain/entities/history_entry.dart';
import 'package:inventrix/features/data_exchange/presentation/bloc/data_center_cubit.dart';
import 'package:inventrix/shared/presentation/widgets/app_content_width.dart';
import 'package:material_ui/material_ui.dart';

/// "5 Dec 2026, 14:30" without any locale package.
String whenText(DateTime time) {
  final t = time.toLocal();
  String two(int v) => v.toString().padLeft(2, '0');
  return '${t.year}-${two(t.month)}-${two(t.day)} ${two(t.hour)}:${two(t.minute)}';
}

/// One line describing a history entry.
String historySummary(HistoryEntry e) {
  if (e.kind == HistoryKind.export) {
    return '${e.totalRows} record(s) as ${e.format ?? 'file'}';
  }
  if (!e.completed) {
    return 'Failed: ${e.message ?? 'nothing was imported'}';
  }
  return '${e.inserted} added, ${e.updated} updated, ${e.skipped} skipped, '
      '${e.failed} failed';
}

/// The Import & Export Center: start an export or an import, get blank
/// templates and see what happened last.
class DataCenterPage extends StatelessWidget {
  /// Creates the page. [datasets] are the datasets with templates.
  const DataCenterPage({required this.datasets, super.key});

  /// Datasets that can be exported / imported.
  final List<DatasetSpec> datasets;

  Widget _last(BuildContext context, String title, HistoryEntry? e) => ListTile(
    leading: Icon(
      e == null
          ? Icons.history
          : (e.completed ? Icons.check_circle_outline : Icons.error_outline),
    ),
    title: Text(title),
    subtitle: Text(
      e == null
          ? 'Nothing yet'
          : '${e.datasets} - ${whenText(e.finishedAt)}\n${historySummary(e)}',
    ),
    isThreeLine: e != null,
  );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Import & Export Center')),
      body: BlocConsumer<DataCenterCubit, DataCenterState>(
        listenWhen: (a, b) => b.error != null && a.error != b.error,
        listener: (context, state) => ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(state.error!))),
        builder: (context, state) {
          final cubit = context.read<DataCenterCubit>();
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Card(
                child: ListTile(
                  key: const Key('data_export_tile'),
                  leading: const Icon(Icons.upload_file_outlined),
                  title: const Text('Export Data'),
                  subtitle: const Text(
                    'Export selected business information into CSV or Excel '
                    'files.',
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => context.push(RoutePaths.dataExport),
                ),
              ),
              Card(
                child: ListTile(
                  key: const Key('data_import_tile'),
                  leading: const Icon(Icons.file_download_outlined),
                  title: const Text('Import Data'),
                  subtitle: const Text(
                    'Import new records or update existing business '
                    'information from CSV or Excel files.',
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () async {
                    await context.push(RoutePaths.dataImport);
                    await cubit.load();
                  },
                ),
              ),
              const SizedBox(height: 8),
              Card(
                child: Column(
                  children: [
                    if (state.loading)
                      const Padding(
                        padding: EdgeInsets.all(16),
                        child: CircularProgressIndicator(),
                      )
                    else ...[
                      _last(
                        context,
                        'Last import',
                        state.imports.isEmpty ? null : state.imports.first,
                      ),
                      _last(
                        context,
                        'Last export',
                        state.exports.isEmpty ? null : state.exports.first,
                      ),
                    ],
                    ListTile(
                      key: const Key('data_history_tile'),
                      leading: const Icon(Icons.history),
                      title: const Text('Import and export history'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => context.push(RoutePaths.dataHistory),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Card(
                child: ExpansionTile(
                  leading: const Icon(Icons.description_outlined),
                  title: const Text('Blank templates'),
                  subtitle: const Text(
                    'Fill one in Excel, then import it.',
                  ),
                  children: [
                    for (final d in datasets)
                      ListTile(
                        title: Text(d.label),
                        subtitle: Text(d.description),
                        trailing: Wrap(
                          children: [
                            TextButton(
                              key: Key('template_xlsx_${d.id}'),
                              onPressed: () => cubit.downloadTemplate(
                                d.id,
                                ExportFormat.xlsx,
                                share: true,
                              ),
                              child: const Text('Excel'),
                            ),
                            TextButton(
                              key: Key('template_csv_${d.id}'),
                              onPressed: () => cubit.downloadTemplate(
                                d.id,
                                ExportFormat.csv,
                                share: true,
                              ),
                              child: const Text('CSV'),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
