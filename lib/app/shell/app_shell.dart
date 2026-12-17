import 'package:go_router/go_router.dart';
import 'package:inventrix/app/theme/app_dimensions.dart';
import 'package:inventrix/app/shell/app_sidebar.dart';
import 'package:inventrix/shared/presentation/widgets/app_bottom_navigation.dart';
import 'package:material_ui/material_ui.dart';

/// Frame around the five main tabs: bottom bar on phones, sidebar on wide
/// screens. The tab content is the [navigationShell] and keeps its own state.
class AppShell extends StatefulWidget {
  /// Creates the shell.
  const AppShell({required this.navigationShell, super.key});

  /// The router's tab container.
  final StatefulNavigationShell navigationShell;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  /// The user's choice; null follows the window width.
  bool? _expanded;

  static const List<AppNavItem> _items = [
    AppNavItem(
      label: 'Dashboard',
      icon: Icons.dashboard_outlined,
      selectedIcon: Icons.dashboard,
    ),
    AppNavItem(
      label: 'Products',
      icon: Icons.inventory_2_outlined,
      selectedIcon: Icons.inventory_2,
    ),
    AppNavItem(
      label: 'Inventory',
      icon: Icons.warehouse_outlined,
      selectedIcon: Icons.warehouse,
    ),
    AppNavItem(
      label: 'Sales',
      icon: Icons.receipt_long_outlined,
      selectedIcon: Icons.receipt_long,
    ),
    AppNavItem(
      label: 'More',
      icon: Icons.more_horiz,
      selectedIcon: Icons.more_horiz,
    ),
  ];

  void _select(int index) => widget.navigationShell.goBranch(
    index,
    initialLocation: index == widget.navigationShell.currentIndex,
  );

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final shell = widget.navigationShell;
    final isWide = width >= AppDimensions.wideLayoutBreakpoint;
    final expanded =
        _expanded ?? width >= AppDimensions.expandedSidebarBreakpoint;
    // One tree for both layouts, so resizing keeps the pages' state.
    return Scaffold(
      body: Row(
        children: [
          if (isWide)
            AppSidebar(
              items: _items,
              selectedIndex: shell.currentIndex,
              onSelected: _select,
              expanded: expanded,
              onToggle: () => setState(() => _expanded = !expanded),
            ),
          Expanded(child: shell),
        ],
      ),
      bottomNavigationBar: isWide
          ? null
          : AppBottomNavigation(
              items: _items,
              selectedIndex: shell.currentIndex,
              onSelected: _select,
            ),
    );
  }
}
