import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Reads an external (keyboard wedge) barcode scanner while no text field has
/// focus. A scan is a fast run of characters ending in Enter. With a text field
/// focused the scanner types into it and nothing happens here.
class BarcodeWedge extends StatefulWidget {
  /// Creates the listener.
  const BarcodeWedge({required this.onCode, required this.child, super.key});

  /// Called with each scanned code.
  final ValueChanged<String> onCode;

  /// The screen part that owns the scanner.
  final Widget child;

  @override
  State<BarcodeWedge> createState() => _BarcodeWedgeState();
}

class _BarcodeWedgeState extends State<BarcodeWedge> {
  /// Longest pause between two characters of one scan.
  static const Duration _maxGap = Duration(milliseconds: 100);

  final StringBuffer _buffer = StringBuffer();
  Duration _last = Duration.zero;

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addEarlyKeyEventHandler(_handle);
  }

  @override
  void dispose() {
    FocusManager.instance.removeEarlyKeyEventHandler(_handle);
    super.dispose();
  }

  KeyEventResult _handle(KeyEvent event) {
    if (event is! KeyDownEvent ||
        !mounted ||
        !TickerMode.of(context) ||
        !(ModalRoute.of(context)?.isCurrent ?? true)) {
      return KeyEventResult.ignored;
    }
    final focus = FocusManager.instance.primaryFocus?.context;
    final keys = HardwareKeyboard.instance;
    if (focus?.findAncestorWidgetOfExactType<EditableText>() != null ||
        keys.isControlPressed ||
        keys.isAltPressed) {
      _buffer.clear();
      return KeyEventResult.ignored;
    }
    if (event.timeStamp - _last > _maxGap) _buffer.clear();
    _last = event.timeStamp;

    if (event.logicalKey == LogicalKeyboardKey.enter ||
        event.logicalKey == LogicalKeyboardKey.numpadEnter) {
      final code = _buffer.toString().trim();
      _buffer.clear();
      if (code.length < 3) return KeyEventResult.ignored;
      widget.onCode(code);
      // Keeps the scanner's Enter from pressing a focused button.
      return KeyEventResult.handled;
    }
    final character = event.character;
    // A lone space stays free to press the focused button.
    if (character == null ||
        character.codeUnitAt(0) < 32 ||
        (character == ' ' && _buffer.isEmpty)) {
      return KeyEventResult.ignored;
    }
    _buffer.write(character);
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
