import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:inventrix/app/theme/app_spacing.dart';
import 'package:inventrix/core/formatters/money_formatter.dart';
import 'package:inventrix/features/credit/presentation/bloc/credit_exposure_cubit.dart';
import 'package:inventrix/shared/presentation/widgets/app_widgets.dart';
import 'package:material_ui/material_ui.dart';

/// The credit figures of the dashboard: credit outstanding and still
/// available, parties over their limit, credit sales and real collections of
/// this month. Shown only when a [CreditExposureCubit] is provided above, so
/// the dashboard works unchanged without it.
class DashboardCreditSection extends StatelessWidget {
  /// Creates the section.
  const DashboardCreditSection({super.key});

  @override
  Widget build(BuildContext context) {
    final CreditExposureCubit cubit;
    try {
      cubit = context.read<CreditExposureCubit>();
    } on Object {
      return const SizedBox.shrink();
    }
    return BlocBuilder<CreditExposureCubit, CreditExposureState>(
      bloc: cubit,
      builder: (context, state) {
        final customers = state.customers;
        final suppliers = state.suppliers;
        final month = state.month;
        if (state.loading || customers == null || suppliers == null) {
          return const SizedBox.shrink();
        }
        const money = MoneyFormatter();
        final cards = <Widget>[
          AppStatCard(
            key: const Key('credit_customer_outstanding'),
            label: 'Customer credit outstanding',
            value: money.format(customers.outstanding),
            subtitle: '${customers.partiesWithLimit} customer(s) with a limit',
            icon: Icons.credit_score_outlined,
            tone: AppTone.neutral,
          ),
          AppStatCard(
            key: const Key('credit_customer_available'),
            label: 'Available customer credit',
            value: money.format(customers.availableCredit),
            subtitle: 'Within the set limits',
            icon: Icons.account_balance_wallet_outlined,
            tone: AppTone.success,
          ),
          AppStatCard(
            key: const Key('credit_customer_over'),
            label: 'Customers over their limit',
            value: '${customers.overLimit.length}',
            subtitle: customers.overLimit.isEmpty
                ? 'None'
                : customers.overLimit.first.partyName,
            icon: Icons.warning_amber_rounded,
            tone: customers.overLimit.isEmpty
                ? AppTone.success
                : AppTone.danger,
            valueTone: customers.overLimit.isEmpty ? null : AppTone.danger,
          ),
          AppStatCard(
            key: const Key('credit_supplier_outstanding'),
            label: 'Supplier credit payable',
            value: money.format(suppliers.outstanding),
            subtitle: '${suppliers.partiesWithLimit} supplier(s) with a limit',
            icon: Icons.north_east,
            tone: AppTone.warning,
          ),
          AppStatCard(
            key: const Key('credit_supplier_over'),
            label: 'Suppliers over their limit',
            value: '${suppliers.overLimit.length}',
            subtitle: suppliers.overLimit.isEmpty
                ? 'None'
                : suppliers.overLimit.first.partyName,
            icon: Icons.warning_amber_rounded,
            tone: suppliers.overLimit.isEmpty
                ? AppTone.success
                : AppTone.danger,
            valueTone: suppliers.overLimit.isEmpty ? null : AppTone.danger,
          ),
          if (month != null) ...[
            AppStatCard(
              key: const Key('credit_sales_month'),
              label: 'Credit sales this month',
              value: money.format(month.creditSales),
              subtitle: 'Not paid at the sale, of ${money.format(month.salesTotal)}',
              icon: Icons.schedule_send_outlined,
              tone: AppTone.neutral,
            ),
            AppStatCard(
              key: const Key('credit_collections_month'),
              label: 'Money collected this month',
              value: money.format(month.collections),
              subtitle: 'Real payments, credit is not cash',
              icon: Icons.payments_outlined,
              tone: AppTone.success,
            ),
          ],
        ];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const AppSectionHeader(title: 'Credit'),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s16),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final columns = constraints.maxWidth >= 600 ? 3 : 2;
                  const gap = AppSpacing.s12;
                  final width =
                      (constraints.maxWidth - gap * (columns - 1)) / columns;
                  return Wrap(
                    spacing: gap,
                    runSpacing: gap,
                    children: [
                      for (final c in cards) SizedBox(width: width, child: c),
                    ],
                  );
                },
              ),
            ),
          ],
        );
      },
    );
  }
}
