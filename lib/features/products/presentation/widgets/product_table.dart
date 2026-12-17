import 'package:inventrix/app/theme/app_spacing.dart';
import 'package:inventrix/app/theme/app_theme_extensions.dart';
import 'package:inventrix/features/products/domain/entities/product.dart';
import 'package:inventrix/shared/presentation/widgets/app_widgets.dart';
import 'package:inventrix/shared/presentation/widgets/stored_image.dart';
import 'package:material_ui/material_ui.dart';

/// Desktop product list: a fixed header over lazily built rows.
class ProductTable extends StatelessWidget {
  /// Creates the table.
  const ProductTable({
    required this.products,
    required this.categoryNames,
    required this.resolveImagePath,
    required this.onOpen,
    super.key,
  });

  /// Products to list.
  final List<Product> products;

  /// Category name by id.
  final Map<String, String> categoryNames;

  /// Turns a stored image path into a file path.
  final Future<String> Function(String) resolveImagePath;

  /// Called with the id of the chosen product.
  final ValueChanged<String> onOpen;

  static const List<int> _flex = [4, 2, 2, 2, 2, 2, 2];

  Widget _row(List<Widget> cells) => Padding(
    padding: const EdgeInsets.symmetric(
      horizontal: AppSpacing.s16,
      vertical: AppSpacing.s8,
    ),
    child: Row(
      children: [
        for (var i = 0; i < cells.length; i++)
          Expanded(
            flex: _flex[i],
            child: Padding(
              padding: const EdgeInsets.only(right: AppSpacing.s12),
              child: Align(
                // The two price columns are right aligned.
                alignment: i == 4 || i == 5
                    ? Alignment.centerRight
                    : Alignment.centerLeft,
                child: cells[i],
              ),
            ),
          ),
      ],
    ),
  );

  Widget _text(String value) =>
      Text(value, maxLines: 1, overflow: TextOverflow.ellipsis);

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Column(
      children: [
        ColoredBox(
          color: colors.neutral.container,
          child: _row([
            for (final label in const [
              'Product',
              'SKU',
              'Barcode',
              'Category',
              'Purchase price',
              'Selling price',
              'Status',
            ])
              Text(label, style: context.appText.tableHeading),
          ]),
        ),
        Expanded(
          child: ListView.separated(
            // Bottom space clears the floating action button.
            padding: const EdgeInsets.only(bottom: 96),
            itemCount: products.length,
            separatorBuilder: (_, _) => const Divider(height: 1),
            itemBuilder: (context, index) {
              final p = products[index];
              return InkWell(
                key: Key('product_${p.id}'),
                onTap: () => onOpen(p.id),
                child: _row([
                  Row(
                    children: [
                      StoredImage(
                        relativePath: p.imagePath,
                        resolvePath: resolveImagePath,
                        size: 36,
                      ),
                      AppSpacing.hGap12,
                      Expanded(child: _text(p.name)),
                    ],
                  ),
                  _text(p.sku),
                  _text(p.barcode ?? '—'),
                  _text(categoryNames[p.categoryId] ?? '—'),
                  AppCurrencyText(p.purchasePrice),
                  AppCurrencyText(p.sellingPrice),
                  AppBadge(label: p.isArchived ? 'Archived' : 'Active'),
                ]),
              );
            },
          ),
        ),
      ],
    );
  }
}
