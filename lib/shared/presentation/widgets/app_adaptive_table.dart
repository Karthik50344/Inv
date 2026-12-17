import 'package:inventrix/app/theme/app_spacing.dart';
import 'package:inventrix/app/theme/app_theme_extensions.dart';
import 'package:material_ui/material_ui.dart';

/// Shows [cards] on narrow areas and a table with lazy rows on wide ones.
class AppAdaptiveTable extends StatelessWidget {
  /// Creates the list.
  const AppAdaptiveTable({
    required this.columns,
    required this.count,
    required this.rowKey,
    required this.cells,
    required this.onTap,
    required this.cards,
    this.numeric = const {},
    super.key,
  });

  /// Column titles; the first column is wider.
  final List<String> columns;

  /// Number of rows.
  final int count;

  /// Key of a row.
  final Key Function(int) rowKey;

  /// Cells of a row, one per column.
  final List<Widget> Function(int) cells;

  /// Called with the tapped row.
  final ValueChanged<int> onTap;

  /// Narrow layout.
  final Widget cards;

  /// Indexes of right aligned columns.
  final Set<int> numeric;

  Widget _row(List<Widget> cells) => Padding(
    padding: const EdgeInsets.symmetric(
      horizontal: AppSpacing.s16,
      vertical: AppSpacing.s12,
    ),
    child: Row(
      children: [
        for (var i = 0; i < cells.length; i++)
          Expanded(
            flex: i == 0 ? 2 : 1,
            child: Padding(
              padding: const EdgeInsets.only(right: AppSpacing.s12),
              child: Align(
                alignment: numeric.contains(i)
                    ? Alignment.centerRight
                    : Alignment.centerLeft,
                child: cells[i],
              ),
            ),
          ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        if (box.maxWidth < 900) return cards;
        return Column(
          children: [
            ColoredBox(
              color: context.appColors.neutral.container,
              child: _row([
                for (final label in columns)
                  Text(label, style: context.appText.tableHeading),
              ]),
            ),
            Expanded(
              child: ListView.separated(
                padding: const EdgeInsets.only(bottom: 96),
                itemCount: count,
                separatorBuilder: (_, _) => const Divider(height: 1),
                itemBuilder: (_, i) => InkWell(
                  key: rowKey(i),
                  onTap: () => onTap(i),
                  child: _row(cells(i)),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
