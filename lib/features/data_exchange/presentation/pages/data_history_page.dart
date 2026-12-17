import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:inventrix/features/data_exchange/domain/entities/history_entry.dart';
import 'package:inventrix/features/data_exchange/presentation/bloc/data_center_cubit.dart';
import 'package:inventrix/features/data_exchange/presentation/pages/data_center_page.dart';
import 'package:inventrix/shared/presentation/widgets/app_content_width.dart';
import 'package:material_ui/material_ui.dart';

/// Import history and export history in two tabs; a tap opens the details
/// with the error report of an import.
class DataHistoryPage extends StatelessWidget {
  /// Creates the page.
  const DataHistoryPage({super.key});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Import & export history'),
          bottom: const TabBar(
            tabs: [
              Tab(key: Key('history_tab_import'), text: 'Imports'),
              Tab(key: Key('history_tab_export'), text: 'Exports'),
            ],
          ),
        ),
        body: BlocBuilder<DataCenterCubit, DataCenterState>(
          builder: (context, state) {
            if (state.loading) {
              return const Center(child: CircularProgressIndicator());
            }
            return TabBarView(
              children: [
                _List(entries: state.imports, empty: 'No imports yet.'),
                _List(entries: state.exports, empty: 'No exports yet.'),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _List extends StatelessWidget {
  const _List({required this.entries, required this.empty});

  final List<HistoryEntry> entries;
  final String empty;

  @override
  Widget build(BuildContext context) {
    if (entries.isEmpty) {
      return Center(child: Text(empty));
    }
    return ListView.separated(
      itemCount: entries.length,
      separatorBuilder: (_, _) => const Divider(height: 1),
      itemBuilder: (context, i) {
        final e = entries[i];
        return ListTile(
          key: Key('history_${e.id}'),
          leading: Icon(
            e.completed ? Icons.check_circle_outline : Icons.error_outline,
          ),
          title: Text('${e.datasets} - ${e.fileName}'),
          subtitle: Text('${whenText(e.finishedAt)}\n${historySummary(e)}'),
          isThreeLine: true,
          onTap: () => _details(context, e),
        );
      },
    );
  }

  void _details(BuildContext context, HistoryEntry e) {
    final cubit = context.read<DataCenterCubit>();
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  e.kind == HistoryKind.import ? 'Import' : 'Export',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 8),
                _row('File', e.fileName),
                _row('Dataset', e.datasets),
                if (e.mode != null) _row('Mode', e.mode!),
                if (e.format != null) _row('Format', e.format!),
                _row('Started', whenText(e.startedAt)),
                _row('Finished', whenText(e.finishedAt)),
                _row('Status', e.completed ? 'Completed' : 'Failed'),
                _row(
                  e.kind == HistoryKind.import ? 'Rows in file' : 'Records',
                  '${e.totalRows}',
                ),
                if (e.kind == HistoryKind.import) ...[
                  _row('Added', '${e.inserted}'),
                  _row('Updated', '${e.updated}'),
                  _row('Skipped', '${e.skipped}'),
                  _row('Failed rows', '${e.failed}'),
                ],
                if (e.message != null) _row('Reason', e.message!),
                if (e.report != null) ...[
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    key: const Key('history_share_report'),
                    onPressed: () => cubit.shareReport(e),
                    icon: const Icon(Icons.ios_share),
                    label: const Text('Share error report (CSV)'),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _row(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 2),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(width: 110, child: Text(label)),
        Expanded(child: Text(value)),
      ],
    ),
  );
}
