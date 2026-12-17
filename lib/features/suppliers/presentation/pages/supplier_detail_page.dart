import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:inventrix/app/router/route_names.dart';
import 'package:inventrix/app/theme/app_spacing.dart';
import 'package:inventrix/app/theme/app_theme_extensions.dart';
import 'package:inventrix/core/formatters/money_formatter.dart';
import 'package:inventrix/features/credit/presentation/widgets/party_credit_card.dart';
import 'package:inventrix/features/payments/domain/entities/party_type.dart';
import 'package:inventrix/features/payments/presentation/widgets/party_balance_card.dart';
import 'package:inventrix/features/products/presentation/bloc/product_detail_cubit.dart';
import 'package:inventrix/features/suppliers/presentation/bloc/supplier_detail_cubit.dart';
import 'package:inventrix/shared/presentation/widgets/app_widgets.dart';
import 'package:material_ui/material_ui.dart';

/// Read-only supplier details with edit and archive actions.
class SupplierDetailPage extends StatelessWidget {
  /// Creates the page for [supplierId]. Provide a [SupplierDetailCubit] above.
  const SupplierDetailPage({required this.supplierId, super.key});

  /// Id of the supplier to show.
  final String supplierId;

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<SupplierDetailCubit, SupplierDetailState>(
      listenWhen: (previous, current) =>
          current.message != null &&
          current.status == DetailStatus.loaded &&
          current.message != previous.message,
      listener: (context, state) => showAppMessage(context, state.message!),
      builder: (context, state) {
        final cubit = context.read<SupplierDetailCubit>();
        final item = state.supplier;
        return Scaffold(
          appBar: AppAppBar(
            title: item?.name ?? 'Supplier',
            actions: [
              if (item != null) ...[
                AppIconButton(
                  key: const Key('edit_supplier'),
                  tooltip: 'Edit',
                  icon: Icons.edit_outlined,
                  onPressed: () async {
                    await context.pushNamed(
                      RouteNames.supplierEdit,
                      pathParameters: {'id': item.id},
                    );
                    await cubit.load(item.id);
                  },
                ),
                AppIconButton(
                  key: const Key('toggle_archive_supplier'),
                  tooltip: item.isArchived ? 'Restore' : 'Archive',
                  icon: item.isArchived
                      ? Icons.unarchive_outlined
                      : Icons.archive_outlined,
                  onPressed: () async {
                    if (item.isArchived) {
                      await cubit.restore();
                      return;
                    }
                    final confirmed = await showConfirmationDialog(
                      context,
                      title: 'Archive supplier?',
                      message:
                          'They will be hidden from lists. History is '
                          'kept and you can restore them later.',
                      confirmLabel: 'Archive',
                      destructive: true,
                    );
                    if (confirmed) {
                      await cubit.archive();
                    }
                  },
                ),
              ],
            ],
          ),
          body: switch (state.status) {
            DetailStatus.loading => const LoadingIndicator(),
            DetailStatus.notFound => const EmptyState(
              icon: Icons.search_off,
              title: 'Supplier not found',
              message: 'It may have been removed or the link is invalid.',
            ),
            DetailStatus.failure => ErrorState(
              message: state.message ?? 'Could not load the supplier.',
              onRetry: () => cubit.load(supplierId),
            ),
            DetailStatus.loaded => _Details(state: state),
          },
        );
      },
    );
  }
}

class _Details extends StatelessWidget {
  const _Details({required this.state});

  final SupplierDetailState state;

  @override
  Widget build(BuildContext context) {
    final item = state.supplier!;
    const formatter = MoneyFormatter();
    final theme = Theme.of(context);
    final tokens = context.appColors;
    final address = [
      item.address,
      item.city,
      item.state,
      item.postalCode,
    ].whereType<String>().join(', ');
    final facts = <(String, String?)>[
      ('Phone', item.phone),
      ('Email', item.email),
      ('Address', address.isEmpty ? null : address),
      ('Tax ID', item.taxId),
      ('Opening balance', formatter.format(item.openingBalance)),
    ];
    return AppContentWidth(
      child: ListView(
        padding: AppSpacing.page,
        children: [
          if (item.isArchived)
            const Align(
              alignment: Alignment.centerLeft,
              child: Padding(
                padding: EdgeInsets.only(bottom: AppSpacing.s12),
                child: AppBadge(label: 'Archived'),
              ),
            ),
          AppCard(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.s16,
              vertical: AppSpacing.s4,
            ),
            child: Column(
              children: [
                for (var i = 0; i < facts.length; i++)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      vertical: AppSpacing.s12,
                    ),
                    decoration: BoxDecoration(
                      border: i == facts.length - 1
                          ? null
                          : Border(bottom: BorderSide(color: tokens.divider)),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          facts[i].$1,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: tokens.textSecondary,
                          ),
                        ),
                        AppSpacing.hGap16,
                        Expanded(
                          child: Text(
                            facts[i].$2 ?? '—',
                            textAlign: TextAlign.end,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          AppSpacing.gap12,
          PartyBalanceCard(type: PartyType.supplier, partyId: item.id),
          AppSpacing.gap12,
          PartyCreditCard(type: PartyType.supplier, partyId: item.id),
          if (item.notes != null) ...[
            AppSpacing.gap12,
            AppCard(
              child: Text(
                item.notes!,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: tokens.textSecondary,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
