import 'package:flutter/services.dart';
import 'package:inventrix/app/theme/app_spacing.dart';
import 'package:inventrix/features/pos/presentation/bloc/pos_cart_cubit.dart';
import 'package:inventrix/features/pos/presentation/widgets/pos_format.dart';
import 'package:inventrix/shared/domain/value_objects/discount.dart';
import 'package:inventrix/shared/presentation/widgets/app_widgets.dart';
import 'package:material_ui/material_ui.dart';

/// The cart: one tile per product with quantity controls, price, discount,
/// tax and line total.
class PosCartList extends StatelessWidget {
  /// Creates the list.
  const PosCartList({
    required this.lines,
    required this.onIncrement,
    required this.onDecrement,
    required this.onRemove,
    required this.onEdit,
    super.key,
  });

  /// The cart lines.
  final List<PosCartLine> lines;

  /// Raise the quantity of a line key.
  final ValueChanged<String> onIncrement;

  /// Lower the quantity of a line key.
  final ValueChanged<String> onDecrement;

  /// Remove a line key.
  final ValueChanged<String> onRemove;

  /// Open the edit sheet of a line key.
  final ValueChanged<String> onEdit;

  @override
  Widget build(BuildContext context) {
    if (lines.isEmpty) {
      return const EmptyState(
        icon: Icons.shopping_cart_outlined,
        title: 'The cart is empty',
        message: 'Scan a barcode or search for a product to start the bill.',
      );
    }
    return ListView.separated(
      key: const Key('pos_cart_list'),
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.s8),
      itemCount: lines.length,
      separatorBuilder: (_, _) => AppSpacing.gap8,
      itemBuilder: (context, index) {
        final line = lines[index];
        return PosCartTile(
          line: line,
          onIncrement: () => onIncrement(line.key),
          onDecrement: () => onDecrement(line.key),
          onRemove: () => onRemove(line.key),
          onEdit: () => onEdit(line.key),
        );
      },
    );
  }
}

/// One cart line.
class PosCartTile extends StatelessWidget {
  /// Creates the tile.
  const PosCartTile({
    required this.line,
    required this.onIncrement,
    required this.onDecrement,
    required this.onRemove,
    required this.onEdit,
    super.key,
  });

  /// The line.
  final PosCartLine line;

  /// Raise quantity.
  final VoidCallback onIncrement;

  /// Lower quantity.
  final VoidCallback onDecrement;

  /// Remove the line.
  final VoidCallback onRemove;

  /// Edit quantity, price and discount.
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final preview = line.preview;
    final product = line.product;
    final code = product.barcode ?? product.sku;
    return AppCard(
      key: Key('pos_line_${line.key}'),
      padding: const EdgeInsets.all(AppSpacing.s12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: InkWell(
                  onTap: onEdit,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        product.name,
                        style: theme.textTheme.titleSmall,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        code,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              IconButton(
                key: Key('pos_remove_${line.key}'),
                tooltip: 'Remove ${product.name}',
                icon: const Icon(Icons.delete_outline),
                onPressed: onRemove,
              ),
            ],
          ),
          AppSpacing.gap8,
          Row(
            children: [
              _Stepper(
                quantity: line.input.quantity,
                unit: preview?.unitSymbol ?? '',
                onIncrement: onIncrement,
                onDecrement: onDecrement,
                onEdit: onEdit,
                lineKey: line.key,
              ),
              const Spacer(),
              if (preview != null)
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      posMoney(preview.total),
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      '${posMoney(preview.unitPrice)} each',
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                )
              else
                Text('—', style: theme.textTheme.titleMedium),
            ],
          ),
          if (preview != null &&
              (preview.discountAmount.isPositive || preview.tax.isPositive))
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.s4),
              child: Wrap(
                spacing: AppSpacing.s12,
                children: [
                  if (preview.discountAmount.isPositive)
                    Text(
                      'Discount − ${posMoney(preview.discountAmount)}',
                      style: theme.textTheme.bodySmall,
                    ),
                  if (preview.tax.isPositive)
                    Text(
                      'Tax ${posMoney(preview.tax)}',
                      style: theme.textTheme.bodySmall,
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _Stepper extends StatelessWidget {
  const _Stepper({
    required this.quantity,
    required this.unit,
    required this.onIncrement,
    required this.onDecrement,
    required this.onEdit,
    required this.lineKey,
  });

  final String quantity;
  final String unit;
  final VoidCallback onIncrement;
  final VoidCallback onDecrement;
  final VoidCallback onEdit;
  final String lineKey;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border.all(color: theme.colorScheme.outlineVariant),
        borderRadius: BorderRadius.circular(24),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            key: Key('pos_minus_$lineKey'),
            tooltip: 'One less',
            icon: const Icon(Icons.remove),
            onPressed: onDecrement,
          ),
          InkWell(
            key: Key('pos_qty_$lineKey'),
            onTap: onEdit,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 44),
              child: Text(
                unit.isEmpty ? quantity : '$quantity $unit',
                textAlign: TextAlign.center,
                style: theme.textTheme.titleMedium,
              ),
            ),
          ),
          IconButton(
            key: Key('pos_plus_$lineKey'),
            tooltip: 'One more',
            icon: const Icon(Icons.add),
            onPressed: onIncrement,
          ),
        ],
      ),
    );
  }
}

/// Opens the edit sheet of a line: quantity always, unit price and discount
/// only when [allowPriceEdit] is on. [onSave] returns field errors (empty
/// when saved).
Future<void> showPosLineEditSheet(
  BuildContext context, {
  required PosCartLine line,
  required bool allowPriceEdit,
  required Future<Map<String, String>> Function({
    required String quantity,
    required String unitPrice,
    required DiscountKind discountKind,
    required String discountValue,
  })
  onSave,
}) => showAppBottomSheet<void>(
  context: context,
  title: line.product.name,
  builder: (_) =>
      _LineEditForm(line: line, allowPriceEdit: allowPriceEdit, onSave: onSave),
);

class _LineEditForm extends StatefulWidget {
  const _LineEditForm({
    required this.line,
    required this.allowPriceEdit,
    required this.onSave,
  });

  final PosCartLine line;
  final bool allowPriceEdit;
  final Future<Map<String, String>> Function({
    required String quantity,
    required String unitPrice,
    required DiscountKind discountKind,
    required String discountValue,
  })
  onSave;

  @override
  State<_LineEditForm> createState() => _LineEditFormState();
}

class _LineEditFormState extends State<_LineEditForm> {
  late final TextEditingController _quantity = TextEditingController(
    text: widget.line.input.quantity,
  );
  late final TextEditingController _price = TextEditingController(
    text:
        widget.line.preview?.unitPrice.toPlainString() ??
        widget.line.input.unitPrice,
  );
  late final TextEditingController _discount = TextEditingController(
    text: widget.line.input.discountValue,
  );
  late DiscountKind _kind = widget.line.input.discountKind;
  Map<String, String> _errors = const {};
  bool _saving = false;

  @override
  void dispose() {
    _quantity.dispose();
    _price.dispose();
    _discount.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) {
      return;
    }
    setState(() => _saving = true);
    final errors = await widget.onSave(
      quantity: _quantity.text,
      unitPrice: _price.text,
      discountKind: _kind,
      discountValue: _discount.text,
    );
    if (!mounted) {
      return;
    }
    if (errors.isEmpty) {
      Navigator.of(context).pop();
      return;
    }
    setState(() {
      _errors = errors;
      _saving = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final keyboard = const TextInputType.numberWithOptions(decimal: true);
    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppTextField(
            key: const Key('pos_edit_quantity'),
            controller: _quantity,
            label: 'Quantity',
            keyboardType: keyboard,
            errorText: _errors['quantity'],
            autofocus: true,
          ),
          if (widget.allowPriceEdit) ...[
            AppSpacing.gap12,
            AppTextField(
              key: const Key('pos_edit_price'),
              controller: _price,
              label: 'Unit price',
              keyboardType: keyboard,
              errorText: _errors['unitPrice'] ?? _errors['product'],
            ),
            AppSpacing.gap12,
            Row(
              children: [
                Expanded(
                  child: AppDropdown<DiscountKind>(
                    label: 'Discount',
                    value: _kind,
                    items: const [
                      AppDropdownItem(value: DiscountKind.none, label: 'None'),
                      AppDropdownItem(
                        value: DiscountKind.percent,
                        label: 'Percent',
                      ),
                      AppDropdownItem(
                        value: DiscountKind.amount,
                        label: 'Amount',
                      ),
                    ],
                    onChanged: (kind) =>
                        setState(() => _kind = kind ?? DiscountKind.none),
                  ),
                ),
                if (_kind != DiscountKind.none) ...[
                  AppSpacing.hGap12,
                  Expanded(
                    child: AppTextField(
                      key: const Key('pos_edit_discount'),
                      controller: _discount,
                      label: _kind == DiscountKind.percent
                          ? 'Percent'
                          : 'Amount',
                      keyboardType: keyboard,
                      errorText: _errors['discount'],
                    ),
                  ),
                ],
              ],
            ),
          ] else
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.s8),
              child: Text(
                'Price and discount changes are turned off in the POS settings.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          AppSpacing.gap16,
          AppButton(
            key: const Key('pos_edit_save'),
            label: 'Save',
            expand: true,
            loading: _saving,
            onPressed: _save,
          ),
          AppSpacing.gap8,
        ],
      ),
    );
  }
}
