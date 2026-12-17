import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Runs [onInvoke] on Ctrl + [letter] while this screen is the visible one,
/// wherever keyboard focus is.
class AppShortcut extends StatefulWidget {
  /// Creates the shortcut.
  const AppShortcut({
    required this.letter,
    required this.onInvoke,
    required this.child,
    super.key,
  });

  /// The key pressed together with Ctrl.
  final LogicalKeyboardKey letter;

  /// The action.
  final VoidCallback onInvoke;

  /// The screen.
  final Widget child;

  @override
  State<AppShortcut> createState() => _AppShortcutState();
}

class _AppShortcutState extends State<AppShortcut> {
  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_handle);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_handle);
    super.dispose();
  }

  bool _handle(KeyEvent event) {
    if (!mounted ||
        event is! KeyDownEvent ||
        event.logicalKey != widget.letter ||
        !HardwareKeyboard.instance.isControlPressed) {
      return false;
    }
    // Hidden tabs and covered pages have their tickers off.
    if (!TickerMode.of(context) ||
        !(ModalRoute.of(context)?.isCurrent ?? true)) {
      return false;
    }
    // Leave the keys alone while a dialog or sheet has focus.
    final focus = FocusManager.instance.primaryFocus?.context;
    if (focus != null && ModalRoute.of(focus) is PopupRoute) return false;
    widget.onInvoke();
    return true;
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
