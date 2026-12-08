import 'package:inventrix/app/theme/app_spacing.dart';
import 'package:inventrix/features/pos/presentation/widgets/pos_format.dart';
import 'package:inventrix/features/products/domain/entities/product.dart';
import 'package:inventrix/shared/presentation/widgets/app_widgets.dart';
import 'package:material_ui/material_ui.dart';

/// Product search (name, SKU or barcode) with the recently added products.
class PosSearchPanel extends StatelessWidget {
  /// Creates the panel.
  const PosSearchPanel({
    required this.query,
    required this.results,
    required this.searching,
    required this.recent,
    required this.onQueryChanged,
    required this.onPick,
    this.controller,
    super.key,
  });

  /// Current query.
  final String query;

  /// Matches.
  final List<Product> results;

  /// Whether a search is running.
  final bool searching;

  /// Recently added products.
  final List<Product> recent;

  /// The query changed.
  final ValueChanged<String> onQueryChanged;

  /// A product was tapped.
  final ValueChanged<Product> onPick;

  /// Controller of the field (so the page can clear it after a sale).
  final TextEditingController? controller;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppSearchField(
          key: const Key('pos_search'),
          controller: controller,
          hintText: 'Search product by name, SKU or barcode',
          padding: EdgeInsets.zero,
          onChanged: onQueryChanged,
        ),
        if (query.isEmpty && recent.isNotEmpty) ...[
          AppSpacing.gap8,
          Text('Recently added', style: theme.textTheme.labelMedium),
          AppSpacing.gap4,
          SizedBox(
            height: 40,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: recent.length,
              separatorBuilder: (_, _) => AppSpacing.hGap8,
              itemBuilder: (context, i) => ActionChip(
                key: Key('pos_recent_${recent[i].id}'),
                label: Text(recent[i].name, overflow: TextOverflow.ellipsis),
                onPressed: () => onPick(recent[i]),
              ),
            ),
          ),
        ],
        if (query.isNotEmpty) ...[
          AppSpacing.gap8,
          if (searching && results.isEmpty)
            const Padding(
              padding: EdgeInsets.all(AppSpacing.s12),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (results.isEmpty)
            Padding(
              padding: const EdgeInsets.all(AppSpacing.s12),
              child: Text(
                'No product matches "$query".',
                style: theme.textTheme.bodyMedium,
              ),
            )
          else
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 260),
              child: AppCard(
                padding: EdgeInsets.zero,
                child: ListView.separated(
                  key: const Key('pos_search_results'),
                  shrinkWrap: true,
                  itemCount: results.length,
                  separatorBuilder: (_, _) => const Divider(height: 1),
                  itemBuilder: (context, i) {
                    final p = results[i];
                    return ListTile(
                      key: Key('pos_result_${p.id}'),
                      dense: true,
                      title: Text(p.name),
                      subtitle: Text(
                        p.barcode == null ? p.sku : '${p.sku} · ${p.barcode}',
                      ),
                      trailing: Text(posMoney(p.sellingPrice)),
                      onTap: () => onPick(p),
                    );
                  },
                ),
              ),
            ),
        ],
      ],
    );
  }
}
