import 'package:inventrix/app/theme/app_radius.dart';
import 'package:material_ui/material_ui.dart';

/// One choice of an [AppDropdown].
class AppDropdownItem<T> {
  /// Creates a choice.
  const AppDropdownItem({required this.value, required this.label});

  /// The value reported when chosen.
  final T value;

  /// Text shown for it.
  final String label;
}

/// A form dropdown with the app look.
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

  @override
  Widget build(BuildContext context) {
    return FormField<T>(
      key: ValueKey<T?>(value),
      initialValue: value,
      validator: validator,
      builder: (field) {
        final selected = items.where((i) => i.value == field.value).firstOrNull;
        final enabled = onChanged != null;
        return InkWell(
          borderRadius: AppRadius.controlRadius,
          onTap: enabled ? () => _open(field) : null,
          child: InputDecorator(
            isEmpty: selected == null && hint == null,
            decoration: InputDecoration(
              labelText: label,
              hintText: hint,
              helperText: helper,
              errorText: errorText ?? field.errorText,
              enabled: enabled,
              prefixIcon: prefixIcon == null ? null : Icon(prefixIcon),
              suffixIcon: const Icon(Icons.arrow_drop_down),
            ),
            child: selected == null
                ? null
                : Text(
                    selected.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
          ),
        );
      },
    );
  }

  Future<void> _open(FormFieldState<T> field) async {
    var query = '';
    // The whole item is returned, so choosing a "None" (null) entry differs
    // from closing the list without choosing.
    final picked = await showDialog<AppDropdownItem<T>>(
      context: field.context,
      builder: (dialog) => StatefulBuilder(
        builder: (context, setState) {
          final matches = [
            for (final i in items)
              if (i.label.toLowerCase().contains(query)) i,
          ];
          return Dialog(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420, maxHeight: 480),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: TextField(
                      key: const Key('dropdown_filter'),
                      autofocus: true,
                      decoration: InputDecoration(
                        labelText: label,
                        hintText: 'Type to filter',
                        prefixIcon: const Icon(Icons.search),
                      ),
                      onChanged: (v) =>
                          setState(() => query = v.trim().toLowerCase()),
                      onSubmitted: (_) {
                        if (matches.isNotEmpty) {
                          Navigator.of(dialog).pop(matches.first);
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
                            shrinkWrap: true,
                            itemCount: matches.length,
                            itemBuilder: (context, index) {
                              final item = matches[index];
                              return ListTile(
                                title: Text(item.label),
                                selected: item.value == field.value,
                                onTap: () => Navigator.of(dialog).pop(item),
                              );
                            },
                          ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    if (picked != null && field.mounted) {
      field.didChange(picked.value);
      onChanged?.call(picked.value);
    }
  }
}
