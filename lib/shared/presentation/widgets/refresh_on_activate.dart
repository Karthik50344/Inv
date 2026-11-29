import 'package:flutter/widgets.dart';

/// Calls [onActivated] each time the tab that holds [child] becomes the
/// visible one again.
///
/// The tabs of the main shell are kept alive while hidden (an indexed
/// stack), so a screen is built once and would otherwise keep showing the
/// figures it loaded the first time. A hidden tab has its tickers disabled
/// (`TickerMode`), which is how this widget notices the change. It does
/// nothing on the first build (the screen loads itself) and in places
/// without a hidden-tab shell, where the mode never changes.
class RefreshOnActivate extends StatefulWidget {
  /// Creates the widget.
  const RefreshOnActivate({
    required this.onActivated,
    required this.child,
    super.key,
  });

  /// Called when the tab becomes visible again.
  final VoidCallback onActivated;

  /// The screen.
  final Widget child;

  @override
  State<RefreshOnActivate> createState() => _RefreshOnActivateState();
}

class _RefreshOnActivateState extends State<RefreshOnActivate> {
  bool? _wasActive;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final active = TickerMode.of(context);
    final was = _wasActive;
    _wasActive = active;
    if (was == false && active) {
      widget.onActivated();
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
