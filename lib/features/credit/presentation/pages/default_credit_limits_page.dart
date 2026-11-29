import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:inventrix/app/theme/app_spacing.dart';
import 'package:inventrix/features/credit/presentation/bloc/default_credit_limits_cubit.dart';
import 'package:inventrix/features/payments/domain/entities/party_type.dart';
import 'package:inventrix/shared/domain/value_objects/money.dart';
import 'package:inventrix/shared/presentation/view_status.dart';
import 'package:inventrix/shared/presentation/widgets/app_widgets.dart';
import 'package:material_ui/material_ui.dart';

/// The default credit limit of customers and of suppliers.
///
/// Every customer (or supplier) without a limit of its own follows the
/// default of its kind; a party can still be given its own limit, or be set
/// to unlimited, on its own screen.
class DefaultCreditLimitsPage extends StatelessWidget {
  /// Creates the page.
  const DefaultCreditLimitsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<DefaultCreditLimitsCubit, DefaultCreditLimitsState>(
      listenWhen: (a, b) =>
          b.message != null && a.messageSerial != b.messageSerial,
      listener: (context, state) => showAppMessage(context, state.message!),
      builder: (context, state) {
        final cubit = context.read<DefaultCreditLimitsCubit>();
        return Scaffold(
          appBar: const AppAppBar(title: 'Default credit limits'),
          body: AppContentWidth(
            child: switch (state.status) {
              ViewStatus.initial ||
              ViewStatus.loading => const LoadingIndicator(),
              ViewStatus.failure => ErrorState(
                message: state.message ?? 'Could not load the limits.',
                onRetry: cubit.load,
              ),
              _ => ListView(
                padding: AppSpacing.page,
                children: [
                  Text(
                    'A customer or supplier without a limit of its own follows '
                    'the default below. You can give any of them their own '
                    'limit, or set them to unlimited, on their screen. '
                    'Changing a default affects only documents posted '
                    'afterwards. Leave a field empty for no default (no '
                    'limit).',
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                  AppSpacing.gap16,
                  _LimitCard(
                    key: const Key('default_limit_customer'),
                    type: PartyType.customer,
                    title: 'Customers',
                    helper: 'The most a customer may owe us.',
                    current: state.customerLimit,
                    busy: state.busy,
                    onSave: (text) => cubit.save(PartyType.customer, text),
                  ),
                  AppSpacing.gap12,
                  _LimitCard(
                    key: const Key('default_limit_supplier'),
                    type: PartyType.supplier,
                    title: 'Suppliers',
                    helper: 'The most we agree to owe a supplier.',
                    current: state.supplierLimit,
                    busy: state.busy,
                    onSave: (text) => cubit.save(PartyType.supplier, text),
                  ),
                ],
              ),
            },
          ),
        );
      },
    );
  }
}

class _LimitCard extends StatefulWidget {
  const _LimitCard({
    required this.type,
    required this.title,
    required this.helper,
    required this.current,
    required this.busy,
    required this.onSave,
    super.key,
  });

  final PartyType type;
  final String title;
  final String helper;
  final Money? current;
  final bool busy;
  final void Function(String text) onSave;

  @override
  State<_LimitCard> createState() => _LimitCardState();
}

class _LimitCardState extends State<_LimitCard> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.current?.toPlainString() ?? '',
  );

  @override
  void didUpdateWidget(_LimitCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.current != widget.current) {
      _controller.text = widget.current?.toPlainString() ?? '';
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final name = widget.type.dbName;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(widget.title, style: Theme.of(context).textTheme.titleMedium),
          AppSpacing.gap8,
          AppTextField(
            key: Key('default_limit_${name}_field'),
            controller: _controller,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            label: 'Default credit limit',
            helper: widget.helper,
          ),
          AppSpacing.gap8,
          Align(
            alignment: Alignment.centerRight,
            child: AppButton(
              key: Key('default_limit_${name}_save'),
              label: 'Save',
              onPressed: widget.busy
                  ? null
                  : () => widget.onSave(_controller.text),
            ),
          ),
        ],
      ),
    );
  }
}
