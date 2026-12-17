import 'package:flutter/services.dart';
import 'package:inventrix/features/pos/domain/services/keyboard_scan_buffer.dart';
import 'package:material_ui/material_ui.dart';

/// Receives scans from an external barcode scanner wherever the keyboard
/// focus is on the current screen.
///
/// While a dialog or sheet covers the screen nothing is added to the bill.
class HardwareScannerListener extends StatefulWidget {
  /// Creates the listener.
  const HardwareScannerListener({
    required this.onScan,
    required this.child,
    this.enabled = true,
    super.key,
  });

  /// A complete code was scanned.
  final ValueChanged<String> onScan;

  /// Whether key presses are watched.
  final bool enabled;

  /// The screen below.
  final Widget child;

  @override
  State<HardwareScannerListener> createState() =>
      _HardwareScannerListenerState();
}

class _HardwareScannerListenerState extends State<HardwareScannerListener> {
  final KeyboardScanBuffer _buffer = KeyboardScanBuffer();

  @override
  void initState() {
    super.initState();
    // An early handler, so the scanner's Enter does not also press whichever
    // button has the focus.
    FocusManager.instance.addEarlyKeyEventHandler(_onKey);
  }

  @override
  void dispose() {
    FocusManager.instance.removeEarlyKeyEventHandler(_onKey);
    super.dispose();
  }

  EditableTextState? get _focusedField => FocusManager
      .instance
      .primaryFocus
      ?.context
      ?.findAncestorStateOfType<EditableTextState>();

  KeyEventResult _onKey(KeyEvent event) {
    if (!widget.enabled || event is! KeyDownEvent) {
      return KeyEventResult.ignored;
    }
    final keys = HardwareKeyboard.instance;
    if (keys.isControlPressed || keys.isAltPressed || keys.isMetaPressed) {
      _buffer.reset();
      return KeyEventResult.ignored;
    }
    final now = DateTime.now();
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter ||
        key == LogicalKeyboardKey.tab) {
      final code = _buffer.finish(now);
      if (code == null) {
        return KeyEventResult.ignored;
      }
      final field = _focusedField;
      if (!(ModalRoute.of(context)?.isCurrent ?? true)) {
        // A sheet or dialog is open: let its own text field have the scan,
        // otherwise swallow it so it cannot press a button.
        return field == null
            ? KeyEventResult.handled
            : KeyEventResult.ignored;
      }
      if (field != null) {
        _removeTyped(field, code);
      }
      widget.onScan(code);
      return KeyEventResult.handled;
    }
    final char = event.character;
    if (char != null && char.isNotEmpty && char.codeUnitAt(0) >= 32) {
      _buffer.add(char, now);
    }
    return KeyEventResult.ignored;
  }

  /// Takes the scanned characters back out of the field they were typed into.
  void _removeTyped(EditableTextState field, String code) {
    final value = field.textEditingValue;
    final end = value.selection.isValid
        ? value.selection.end
        : value.text.length;
    final start = end - code.length;
    if (start < 0 ||
        value.text.substring(start, end).toLowerCase() != code.toLowerCase()) {
      return;
    }
    field.userUpdateTextEditingValue(
      TextEditingValue(
        text: value.text.replaceRange(start, end, ''),
        selection: TextSelection.collapsed(offset: start),
      ),
      SelectionChangedCause.keyboard,
    );
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
