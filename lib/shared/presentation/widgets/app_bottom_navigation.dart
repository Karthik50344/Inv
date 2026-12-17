import 'package:inventrix/app/theme/app_theme_extensions.dart';
import 'package:material_ui/material_ui.dart';

/// One destination of the bottom bar or sidebar.
class AppNavItem {
  /// Creates a destination.
  const AppNavItem({
    required this.label,
    required this.icon,
    required this.selectedIcon,
  });

  /// Text under the icon.
  final String label;

  /// Icon when not selected.
  final IconData icon;

  /// Icon when selected.
  final IconData selectedIcon;
}

/// Bottom navigation for phones: a Material [NavigationBar] with a hairline
/// top border, always showing labels.
class AppBottomNavigation extends StatelessWidget {
  /// Creates the bar.
  const AppBottomNavigation({
    required this.items,
    required this.selectedIndex,
    required this.onSelected,
    super.key,
  });

  /// Destinations.
  final List<AppNavItem> items;

  /// Index of the active destination.
  final int selectedIndex;

  /// Called with the tapped index.
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: context.appColors.border)),
      ),
      child: NavigationBar(
        selectedIndex: selectedIndex,
        onDestinationSelected: onSelected,
        destinations: [
          for (final item in items)
            NavigationDestination(
              icon: Icon(item.icon),
              selectedIcon: Icon(item.selectedIcon),
              label: item.label,
            ),
        ],
      ),
    );
  }
}
