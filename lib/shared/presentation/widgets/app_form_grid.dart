import 'package:material_ui/material_ui.dart';

/// Lays fields out in two columns when there is room, otherwise in one.
/// The tree is the same at every width, so resizing keeps focus.
class AppFormGrid extends StatelessWidget {
  /// Creates the grid.
  const AppFormGrid({
    required this.children,
    this.fullWidth = const {},
    super.key,
  });

  /// Fields, in tab order.
  final List<Widget> children;

  /// Indexes of fields that always take a whole row.
  final Set<int> fullWidth;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        const gap = 16.0;
        final half = box.maxWidth >= 600
            ? (box.maxWidth - gap) / 2
            : box.maxWidth;
        return Wrap(
          spacing: gap,
          children: [
            for (var i = 0; i < children.length; i++)
              SizedBox(
                width: fullWidth.contains(i) ? box.maxWidth : half,
                child: children[i],
              ),
          ],
        );
      },
    );
  }
}
