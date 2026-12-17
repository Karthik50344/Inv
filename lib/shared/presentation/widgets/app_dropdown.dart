import 'dart:math' as math;

import 'package:flutter/painting.dart' show MatrixUtils;
import 'package:flutter/services.dart';
import 'package:inventrix/app/theme/app_radius.dart';
import 'package:material_ui/material_ui.dart';

/// One choice of an [AppDropdown].
class AppDropdownItem<T> {
  /// Creates a choice.
  const AppDropdownItem({
    required this.value,
    required this.label,
    this.subtitle,
    this.key,
  });

  /// The value reported when chosen.
  final T value;

  /// Text shown for it.
  final String label;

  /// A second line in the list, also matched by the filter.
  final String? subtitle;

  /// Key of the row in the list.
  final Key? key;
}

/// A form dropdown with the app look. The list opens attached to the field,
/// with a filter box on top, and flips above it when there is no room below.
///
/// Rebuilds its inner field when [value] changes from outside, so it can be
/// driven by a BLoC state like any other controlled input.
class AppDropdown<T> extends StatelessWidget {
  /// Creates a dropdown.
  const AppDropdown({
    required this.items,
    required this.onChanged,
    this.value,
    this.label,
    this.hint,
    this.validator,
    this.prefixIcon,
    this.helper,
    this.errorText,
    this.onOpenChanged,
    super.key,
  });

  /// The choices.
  final List<AppDropdownItem<T>> items;

  /// Called with the chosen value; null disables the dropdown.
  final ValueChanged<T?>? onChanged;

  /// The selected value.
  final T? value;

  /// Floating label.
  final String? label;

  /// Placeholder.
  final String? hint;

  /// Form validator.
  final FormFieldValidator<T>? validator;

  /// Icon at the start.
  final IconData? prefixIcon;

  /// Small explanation under the field.
  final String? helper;

  /// Error shown under the field (for screens that validate without a
  /// `Form`).
  final String? errorText;

  /// Told when the list opens (true) and closes (false).
  final ValueChanged<bool>? onOpenChanged;

  @override
  Widget build(BuildContext context) {
    return FormField<T>(
      key: ValueKey<T?>(value),
      initialValue: value,
      validator: validator,
      builder: (field) => _DropdownMenu<T>(dropdown: this, field: field),
    );
  }
}

class _DropdownMenu<T> extends StatefulWidget {
  const _DropdownMenu({required this.dropdown, required this.field});

  final AppDropdown<T> dropdown;
  final FormFieldState<T> field;

  @override
  State<_DropdownMenu<T>> createState() => _DropdownMenuState<T>();
}

class _DropdownMenuState<T> extends State<_DropdownMenu<T>> {
  static const double _maxHeight = 360;
  static const double _minHeight = 144;
  static const double _comfortableHeight = 240;
  static const double _margin = 8;

  final OverlayPortalController _portal = OverlayPortalController();
  bool _open = false;

  void _setOpen(bool open) {
    if (open == _open) {
      return;
    }
    setState(() => _open = open);
    open ? _portal.show() : _portal.hide();
    widget.dropdown.onOpenChanged?.call(open);
  }

  @override
  void dispose() {
    // Removed while open (the value changed from outside): still report it.
    final onOpenChanged = widget.dropdown.onOpenChanged;
    if (_open && onOpenChanged != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => onOpenChanged(false));
    }
    super.dispose();
  }

  void _pick(AppDropdownItem<T> item) {
    _setOpen(false);
    widget.field.didChange(item.value);
    widget.dropdown.onChanged?.call(item.value);
  }

  @override
  Widget build(BuildContext context) {
    final dropdown = widget.dropdown;
    final field = widget.field;
    final selected = dropdown.items
        .where((i) => i.value == field.value)
        .firstOrNull;
    final enabled = dropdown.onChanged != null;
    // Back closes the list before it leaves the screen.
    return PopScope(
      canPop: !_open,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          _setOpen(false);
        }
      },
      child: TapRegion(
        groupId: this,
        onTapOutside: _open ? (_) => _setOpen(false) : null,
        child: OverlayPortal.overlayChildLayoutBuilder(
          controller: _portal,
          overlayChildBuilder: _buildMenu,
          child: InkWell(
            borderRadius: AppRadius.controlRadius,
            onTap: enabled ? () => _setOpen(!_open) : null,
            child: InputDecorator(
              isFocused: _open,
              isEmpty: selected == null && dropdown.hint == null,
              decoration: InputDecoration(
                labelText: dropdown.label,
                hintText: dropdown.hint,
                // Hidden while open, so the list touches the field itself.
                helperText: _open ? null : dropdown.helper,
                errorText: _open
                    ? null
                    : dropdown.errorText ?? field.errorText,
                enabled: enabled,
                prefixIcon: dropdown.prefixIcon == null
                    ? null
                    : Icon(dropdown.prefixIcon),
                suffixIcon: Icon(
                  _open ? Icons.arrow_drop_up : Icons.arrow_drop_down,
                ),
              ),
              child: selected == null
                  ? null
                  : Text(
                      selected.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildMenu(BuildContext context, OverlayChildLayoutInfo info) {
    final origin = MatrixUtils.transformPoint(
      info.childPaintTransform,
      Offset.zero,
    );
    // The part of the overlay the keyboard covers. An overlay that already
    // shrank for the keyboard is not reduced twice.
    final view = View.of(context);
    final keyboard = view.viewInsets.bottom / view.devicePixelRatio;
    final screen = view.physicalSize.height / view.devicePixelRatio;
    final covered = math.max(
      0.0,
      keyboard - (screen - info.overlaySize.height),
    );
    final below =
        info.overlaySize.height -
        covered -
        origin.dy -
        info.childSize.height -
        _margin;
    final above = origin.dy - MediaQuery.paddingOf(context).top - _margin;
    final openBelow = below >= _comfortableHeight || below >= above;
    final room = openBelow ? below : above;

    return Stack(
      children: [
        Positioned(
          left: origin.dx,
          width: info.childSize.width,
          top: openBelow ? origin.dy + info.childSize.height : null,
          bottom: openBelow ? null : info.overlaySize.height - origin.dy,
          child: TapRegion(
            groupId: this,
            child: CallbackShortcuts(
              bindings: {
                const SingleActivator(LogicalKeyboardKey.escape): () =>
                    _setOpen(false),
              },
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: room.clamp(_minHeight, _maxHeight),
                ),
                child: _DropdownList<T>(
                  items: widget.dropdown.items,
                  value: widget.field.value,
                  onPick: _pick,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _DropdownList<T> extends StatefulWidget {
  const _DropdownList({
    required this.items,
    required this.value,
    required this.onPick,
  });

  final List<AppDropdownItem<T>> items;
  final T? value;
  final ValueChanged<AppDropdownItem<T>> onPick;

  @override
  State<_DropdownList<T>> createState() => _DropdownListState<T>();
}

class _DropdownListState<T> extends State<_DropdownList<T>> {
  String _query = '';

  bool _matches(AppDropdownItem<T> item) =>
      item.label.toLowerCase().contains(_query) ||
      (item.subtitle?.toLowerCase().contains(_query) ?? false);

  @override
  Widget build(BuildContext context) {
    final matches = widget.items.where(_matches).toList();
    return Material(
      key: const Key('dropdown_menu'),
      elevation: 2,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: AppRadius.controlRadius,
        side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.all(8),
            child: TextField(
              key: const Key('dropdown_filter'),
              autofocus: true,
              decoration: const InputDecoration(
                isDense: true,
                hintText: 'Type to filter',
                prefixIcon: Icon(Icons.search),
              ),
              onChanged: (v) => setState(() => _query = v.trim().toLowerCase()),
              onSubmitted: (_) {
                if (matches.isNotEmpty) {
                  widget.onPick(matches.first);
                }
              },
            ),
          ),
          Flexible(
            child: matches.isEmpty
                ? const Padding(
                    padding: EdgeInsets.all(16),
                    child: Text('No matches'),
                  )
                : ListView.builder(
                    padding: EdgeInsets.zero,
                    shrinkWrap: true,
                    itemCount: matches.length,
                    itemBuilder: (context, index) {
                      final item = matches[index];
                      final subtitle = item.subtitle;
                      return ListTile(
                        key: item.key,
                        dense: true,
                        title: Text(item.label),
                        subtitle: subtitle == null ? null : Text(subtitle),
                        selected: item.value == widget.value,
                        onTap: () => widget.onPick(item),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
