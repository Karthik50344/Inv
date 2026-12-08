import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';
import 'package:inventrix/app/theme/app_spacing.dart';
import 'package:inventrix/features/pos/presentation/bloc/pos_checkout_cubit.dart';
import 'package:inventrix/features/pos/presentation/bloc/pos_reprint_cubit.dart';
import 'package:inventrix/features/pos/presentation/widgets/receipt_preview.dart';
import 'package:inventrix/shared/domain/value_objects/money.dart';
import 'package:inventrix/shared/presentation/view_status.dart';
import 'package:inventrix/shared/presentation/widgets/app_widgets.dart';
import 'package:material_ui/material_ui.dart';

/// Recent POS sales: tap one to see its receipt and print or share it again.
Future<void> showPosRecentSalesSheet(
  BuildContext context, {
  required PosReprintCubit cubit,
  required String Function(int minor) formatTotal,
}) => showAppBottomSheet<void>(
  context: context,
  title: 'Recent sales',
  builder: (_) => BlocProvider<PosReprintCubit>.value(
    value: cubit,
    child: _RecentBody(formatTotal: formatTotal),
  ),
);

class _RecentBody extends StatelessWidget {
  const _RecentBody({required this.formatTotal});

  final String Function(int minor) formatTotal;

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<PosReprintCubit>();
    return BlocBuilder<PosReprintCubit, PosReprintState>(
      builder: (context, state) {
        final theme = Theme.of(context);
        if (state.receipt != null) {
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  key: const Key('pos_recent_back'),
                  onPressed: cubit.back,
                  icon: const Icon(Icons.arrow_back),
                  label: const Text('All sales'),
                ),
              ),
              if (state.document != null)
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 360),
                  child: SingleChildScrollView(
                    child: ReceiptPreview(document: state.document!),
                  ),
                ),
              if (state.message != null)
                Padding(
                  padding: const EdgeInsets.only(top: AppSpacing.s8),
                  child: Text(
                    state.message!,
                    style: TextStyle(
                      color: state.printStatus == PosPrintStatus.failed
                          ? theme.colorScheme.error
                          : theme.colorScheme.primary,
                    ),
                  ),
                ),
              AppSpacing.gap12,
              Row(
                children: [
                  Expanded(
                    child: AppButton(
                      key: const Key('pos_reprint'),
                      label: 'Print again',
                      icon: Icons.print_outlined,
                      loading: state.printStatus == PosPrintStatus.printing,
                      onPressed: cubit.print,
                    ),
                  ),
                  AppSpacing.hGap12,
                  Expanded(
                    child: AppButton(
                      key: const Key('pos_reshare'),
                      label: 'Share PDF',
                      icon: Icons.ios_share,
                      variant: AppButtonVariant.secondary,
                      onPressed: cubit.share,
                    ),
                  ),
                ],
              ),
              AppSpacing.gap8,
            ],
          );
        }
        switch (state.status) {
          case ViewStatus.loading:
          case ViewStatus.initial:
            return const Padding(
              padding: EdgeInsets.all(AppSpacing.s24),
              child: Center(child: CircularProgressIndicator()),
            );
          case ViewStatus.failure:
            return ErrorState(
              message: state.message ?? 'Recent sales could not be loaded.',
              onRetry: cubit.load,
            );
          case ViewStatus.empty:
            return const EmptyState(
              icon: Icons.receipt_long_outlined,
              title: 'No sales yet',
              message: 'Sales completed in POS billing appear here.',
            );
          case ViewStatus.loaded:
            final fmt = DateFormat('d MMM, h:mm a');
            return ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 420),
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final s in state.items)
                    ListTile(
                      key: Key('pos_recent_${s.invoiceId}'),
                      leading: const Icon(Icons.receipt_long_outlined),
                      title: Text(s.number),
                      subtitle: Text(
                        fmt.format(
                          DateTime.fromMillisecondsSinceEpoch(
                            s.savedAtMs,
                            isUtc: true,
                          ).toLocal(),
                        ),
                      ),
                      trailing: Text(formatTotal(s.totalMinor)),
                      enabled: !state.opening,
                      onTap: () => cubit.open(s.invoiceId),
                    ),
                ],
              ),
            );
        }
      },
    );
  }
}
