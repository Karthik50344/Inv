/// Spacing, radius and layout constants.
abstract final class AppDimensions {
  static const double spaceXs = 4;
  static const double spaceSm = 8;
  static const double spaceMd = 16;
  static const double spaceLg = 24;
  static const double spaceXl = 32;

  static const double radiusSm = 8;
  static const double radiusMd = 12;
  static const double radiusLg = 16;

  /// Minimum touch target size.
  static const double minTouchTarget = 48;

  /// Width at which navigation switches from a bottom bar to a rail.
  static const double wideLayoutBreakpoint = 720;

  /// Maximum width of centered content on large screens.
  static const double expandedSidebarBreakpoint = 1200;
  static const double sidebarWidth = 240;
  static const double sidebarCollapsedWidth = 72;
  static const double maxContentWidth = 840;
}
