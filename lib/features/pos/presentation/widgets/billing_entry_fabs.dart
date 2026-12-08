import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:inventrix/app/theme/app_spacing.dart';
import 'package:inventrix/features/pos/domain/entities/pos_settings.dart';
import 'package:inventrix/features/pos/presentation/bloc/billing_mode_cubit.dart';
import 'package:material_ui/material_ui.dart';

/// The two ways to start a sale on the Sales page: the detailed invoice (the
/// existing New Sale form, unchanged) and the POS screen. The default billing
/// mode decides which one is the filled, primary button.
class BillingEntryFabs extends StatelessWidget {
  /// Creates the buttons.
  const BillingEntryFabs({
    required this.onNewSale,
    required this.onPos,
    super.key,
  });

  /// Opens the detailed New Sale form.
  final VoidCallback onNewSale;

  /// Opens POS billing.
  final VoidCallback onPos;

  @override
  Widget build(BuildContext context) {
    final mode = context.watch<BillingModeCubit>().state;
    final theme = Theme.of(context);
    final posFirst = mode == BillingMode.pos;
    Widget detailed(bool primary) => FloatingActionButton.extended(
      key: const Key('add_sale'),
      heroTag: 'add_sale',
      onPressed: onNewSale,
      icon: const Icon(Icons.add),
      label: const Text('New sale'),
      backgroundColor: primary ? null : theme.colorScheme.surfaceContainerHigh,
      foregroundColor: primary ? null : theme.colorScheme.onSurface,
    );
    Widget pos(bool primary) => FloatingActionButton.extended(
      key: const Key('open_pos'),
      heroTag: 'open_pos',
      onPressed: onPos,
      icon: const Icon(Icons.point_of_sale),
      label: const Text('POS billing'),
      backgroundColor: primary ? null : theme.colorScheme.surfaceContainerHigh,
      foregroundColor: primary ? null : theme.colorScheme.onSurface,
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        if (posFirst) ...[
          detailed(false),
          AppSpacing.gap8,
          pos(true),
        ] else ...[
          pos(false),
          AppSpacing.gap8,
          detailed(true),
        ],
      ],
    );
  }
}
