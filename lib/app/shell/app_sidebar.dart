import 'package:go_router/go_router.dart';
import 'package:inventrix/app/router/more_destinations.dart';
import 'package:inventrix/app/router/route_paths.dart';
import 'package:inventrix/app/theme/app_dimensions.dart';
import 'package:inventrix/app/theme/app_spacing.dart';
import 'package:inventrix/app/theme/app_theme_extensions.dart';
import 'package:inventrix/shared/presentation/widgets/app_bottom_navigation.dart';
import 'package:material_ui/material_ui.dart';

/// Desktop and tablet navigation: the main tabs plus the More sections.
class AppSidebar extends StatelessWidget {
  /// Creates the sidebar.
  const AppSidebar({
    required this.items,
    required this.selectedIndex,
    required this.onSelected,
    required this.expanded,
    required this.onToggle,
    super.key,
  });

  /// Main tabs; the last one is More.
  final List<AppNavItem> items;

  /// Active tab.
  final int selectedIndex;

  /// Called with the tapped tab.
  final ValueChanged<int> onSelected;

  /// Whether labels are shown.
  final bool expanded;

  /// Expands or collapses the sidebar.
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final location = GoRouterState.of(context).uri.path;
    bool isAt(String path) => location == path || location.startsWith('$path/');
    final onSection = moreDestinations.any((d) => isAt(d.path));
    final more = items.length - 1;

    Widget tab(int i) {
      final active = i == selectedIndex && !(i == more && onSection);
      return _SidebarItem(
        label: items[i].label,
        icon: active ? items[i].selectedIcon : items[i].icon,
        selected: active,
        expanded: expanded,
        onTap: () => onSelected(i),
      );
    }

    return Material(
      color: Theme.of(context).colorScheme.surface,
      child: Container(
        width: expanded
            ? AppDimensions.sidebarWidth
            : AppDimensions.sidebarCollapsedWidth,
        decoration: BoxDecoration(
          border: Border(right: BorderSide(color: context.appColors.border)),
        ),
        child: SafeArea(
          right: false,
          child: Column(
            children: [
              Align(
                alignment: expanded ? Alignment.centerRight : Alignment.center,
                child: IconButton(
                  tooltip: expanded ? 'Collapse sidebar' : 'Expand sidebar',
                  icon: Icon(expanded ? Icons.menu_open : Icons.menu),
                  onPressed: onToggle,
                ),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.all(AppSpacing.s8),
                  children: [
                    for (var i = 0; i < more; i++) tab(i),
                    const Divider(),
                    for (final d in moreDestinations)
                      _SidebarItem(
                        label: d.title,
                        icon: d.icon,
                        selected: isAt(d.path),
                        expanded: expanded,
                        // POS is full screen, so keep a way back.
                        onTap: () => d.path == RoutePaths.pos
                            ? context.push(d.path)
                            : context.go(d.path),
                      ),
                    const Divider(),
                    tab(more),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SidebarItem extends StatelessWidget {
  const _SidebarItem({
    required this.label,
    required this.icon,
    required this.selected,
    required this.expanded,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final bool expanded;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = selected
        ? scheme.onSecondaryContainer
        : scheme.onSurfaceVariant;
    final item = Semantics(
      selected: selected,
      button: true,
      label: expanded ? null : label,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Material(
          color: selected ? scheme.secondaryContainer : Colors.transparent,
          borderRadius: BorderRadius.circular(AppDimensions.radiusSm),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: SizedBox(
              height: 44,
              child: Row(
                mainAxisAlignment: expanded
                    ? MainAxisAlignment.start
                    : MainAxisAlignment.center,
                children: [
                  if (expanded) const SizedBox(width: AppSpacing.s12),
                  Icon(icon, size: 22, color: color),
                  if (expanded) ...[
                    const SizedBox(width: AppSpacing.s12),
                    Expanded(
                      child: Text(
                        label,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.labelLarge
                            ?.copyWith(color: color),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
    return expanded ? item : Tooltip(message: label, child: item);
  }
}
