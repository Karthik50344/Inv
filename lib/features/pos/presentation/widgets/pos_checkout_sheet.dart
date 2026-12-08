import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:inventrix/app/theme/app_spacing.dart';
import 'package:inventrix/features/credit/presentation/widgets/credit_dialogs.dart';
import 'package:inventrix/features/pos/domain/receipt/receipt_document.dart';
import 'package:inventrix/features/pos/presentation/bloc/pos_cart_cubit.dart';
import 'package:inventrix/features/pos/presentation/bloc/pos_checkout_cubit.dart';
import 'package:inventrix/features/pos/presentation/widgets/pos_format.dart';
import 'package:inventrix/features/pos/presentation/widgets/pos_totals_card.dart';
import 'package:inventrix/features/pos/presentation/widgets/receipt_preview.dart';
import 'package:inventrix/shared/domain/value_objects/money.dart';
import 'package:inventrix/shared/presentation/widgets/app_widgets.dart';
import 'package:material_ui/material_ui.dart';

/// Opens the checkout: payment entry, then (after the sale is saved) the
/// receipt with print, share and new-sale actions.
///
/// Returns `true` when a sale was completed, so the page can start the next
/// one.
Future<bool> showPosCheckoutSheet(
  BuildContext context, {
  required PosCartCubit cart,
  required PosCheckoutCubit checkout,
  required Future<ReceiptDocument?> Function() receiptDocument,
}) async {
  await checkout.open(
    total: cart.state.totals!.total,
    registeredCustomer: cart.state.customerId != null,
  );
  if (!context.mounted) {
    return false;
  }
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    isDismissible: true,
    enableDrag: false,
    constraints: const BoxConstraints(maxWidth: 640),
    builder: (_) => MultiBlocProvider(
      providers: [
        BlocProvider<PosCartCubit>.value(value: cart),
        BlocProvider<PosCheckoutCubit>.value(value: checkout),
      ],
      child: _CheckoutBody(receiptDocument: receiptDocument),
    ),
  );
  return checkout.state.status == PosCheckoutStatus.completed;
}

class _CheckoutBody extends StatelessWidget {
  const _CheckoutBody({required this.receiptDocument});

  final Future<ReceiptDocument?> Function() receiptDocument;

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<PosCheckoutCubit, PosCheckoutState>(
      listenWhen: (a, b) =>
          a.creditFailure != b.creditFailure && b.creditFailure != null,
      listener: (context, state) async {
        final checkout = context.read<PosCheckoutCubit>();
        final cart = context.read<PosCartCubit>();
        final request = await showCreditOverrideDialog(
          context,
          state.creditFailure!,
        );
        if (request != null) {
          await checkout.complete(
            lines: cart.inputs,
            customerId: cart.state.customerId,
            override: request,
          );
        }
      },
      builder: (context, state) {
        final cart = context.watch<PosCartCubit>().state;
        final completed = state.status == PosCheckoutStatus.completed;
        return PopScope(
          // The sale is being saved: do not let a back gesture close the
          // sheet and leave the cashier guessing whether it went through.
          canPop: state.status != PosCheckoutStatus.submitting,
          child: SafeArea(
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(
                AppSpacing.s16,
                AppSpacing.s16,
                AppSpacing.s16,
                AppSpacing.s16 + MediaQuery.of(context).viewInsets.bottom,
              ),
              child: switch (state.status) {
                PosCheckoutStatus.loading => const Padding(
                  padding: EdgeInsets.all(AppSpacing.s32),
                  child: Center(child: CircularProgressIndicator()),
                ),
                PosCheckoutStatus.failure => Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ErrorState(
                      message: state.message ?? 'Checkout is not available.',
                    ),
                  ],
                ),
                _ when completed => _Done(receiptDocument: receiptDocument),
                _ => _Payment(cart: cart, state: state),
              },
            ),
          ),
        );
      },
    );
  }
}

class _Payment extends StatelessWidget {
  const _Payment({required this.cart, required this.state});

  final PosCartState cart;
  final PosCheckoutState state;

  @override
  Widget build(BuildContext context) {
    final checkout = context.read<PosCheckoutCubit>();
    final theme = Theme.of(context);
    final summary = state.summary;
    final total = state.total!;
    final submitting = state.status == PosCheckoutStatus.submitting;
    final cashEntryIndex = state.entries.indexWhere(
      (e) => e.methodId == state.cashMethodId,
    );
    final unusedMethods = [
      for (final m in state.methods)
        if (!state.entries.any((e) => e.methodId == m.id)) m,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Checkout', style: theme.textTheme.titleLarge),
        AppSpacing.gap12,
        PosTotalsCard(
          totals: cart.totals!,
          taxSummary: cart.taxSummary,
          received: summary?.tendered,
          change: summary?.change,
          balance: summary?.balanceDue,
          compact: true,
        ),
        AppSpacing.gap16,
        Text('Payment method', style: theme.textTheme.labelLarge),
        AppSpacing.gap8,
        Wrap(
          spacing: AppSpacing.s8,
          runSpacing: AppSpacing.s8,
          children: [
            for (final m in state.methods)
              ChoiceChip(
                key: Key('pos_method_${m.id}'),
                label: Text(m.name),
                selected:
                    state.entries.length == 1 &&
                    state.entries.single.methodId == m.id,
                onSelected: submitting
                    ? null
                    : (_) => checkout.selectMethod(m.id),
              ),
          ],
        ),
        AppSpacing.gap16,
        for (final (index, entry) in state.entries.indexed) ...[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: _AmountField(
                  key: ValueKey('pos_amount_${entry.methodId}'),
                  label: state.entries.length == 1
                      ? 'Amount received · ${state.methodName(entry.methodId)}'
                      : state.methodName(entry.methodId),
                  initial: entry.text,
                  enabled: !submitting,
                  onChanged: (text) => checkout.setAmount(index, text),
                  onExact: () => checkout.fillRemaining(index),
                ),
              ),
              if (state.entries.length > 1)
                IconButton(
                  key: Key('pos_remove_payment_$index'),
                  tooltip: 'Remove this payment',
                  icon: const Icon(Icons.close),
                  onPressed: submitting
                      ? null
                      : () => checkout.removeEntry(index),
                ),
            ],
          ),
          AppSpacing.gap8,
        ],
        if (cashEntryIndex >= 0 && state.entries.length == 1)
          _QuickCash(
            total: total,
            enabled: !submitting,
            onPick: (amount) =>
                checkout.setAmount(cashEntryIndex, amount.toPlainString()),
          ),
        if (unusedMethods.isNotEmpty)
          Align(
            alignment: Alignment.centerLeft,
            child: PopupMenuButton<String>(
              key: const Key('pos_split'),
              enabled: !submitting,
              tooltip: 'Split the payment',
              onSelected: checkout.addSplit,
              itemBuilder: (_) => [
                for (final m in unusedMethods)
                  PopupMenuItem(value: m.id, child: Text('Add ${m.name}')),
              ],
              child: const Padding(
                padding: EdgeInsets.symmetric(vertical: AppSpacing.s8),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.call_split),
                    AppSpacing.hGap8,
                    Text('Split payment'),
                  ],
                ),
              ),
            ),
          ),
        if (summary != null && summary.change.isPositive)
          _Callout(
            key: const Key('pos_change_due'),
            icon: Icons.currency_exchange,
            text: 'Give back ${posMoney(summary.change)}',
          ),
        if (summary != null && summary.hasBalance && summary.isValid)
          _Callout(
            icon: Icons.schedule,
            text: '${posMoney(summary.balanceDue)} will be pay later.',
          ),
        if (summary?.problem != null)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.s4),
            child: Text(
              summary!.problem!,
              style: TextStyle(color: theme.colorScheme.error),
            ),
          ),
        if (state.message != null)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.s8),
            child: Text(
              state.message!,
              key: const Key('pos_checkout_error'),
              style: TextStyle(color: theme.colorScheme.error),
            ),
          ),
        AppSpacing.gap16,
        AppButton(
          key: const Key('pos_complete_sale'),
          label: 'Complete sale · ${posMoney(total)}',
          icon: Icons.check_circle_outline,
          expand: true,
          loading: submitting,
          onPressed: state.canComplete
              ? () => checkout.complete(
                  lines: context.read<PosCartCubit>().inputs,
                  customerId: cart.customerId,
                )
              : null,
        ),
        AppSpacing.gap8,
        AppButton(
          key: const Key('pos_checkout_back'),
          label: 'Back to cart',
          variant: AppButtonVariant.secondary,
          expand: true,
          onPressed: submitting ? null : () => Navigator.of(context).pop(),
        ),
      ],
    );
  }
}

class _AmountField extends StatefulWidget {
  const _AmountField({
    required this.label,
    required this.initial,
    required this.enabled,
    required this.onChanged,
    required this.onExact,
    super.key,
  });

  final String label;
  final String initial;
  final bool enabled;
  final ValueChanged<String> onChanged;
  final VoidCallback onExact;

  @override
  State<_AmountField> createState() => _AmountFieldState();
}

class _AmountFieldState extends State<_AmountField> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initial,
  );

  @override
  void didUpdateWidget(_AmountField old) {
    super.didUpdateWidget(old);
    // Keep what the cashier is typing; follow changes made by buttons.
    if (widget.initial != old.initial && widget.initial != _controller.text) {
      _controller.value = TextEditingValue(
        text: widget.initial,
        selection: TextSelection.collapsed(offset: widget.initial.length),
      );
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AppTextField(
    controller: _controller,
    label: widget.label,
    enabled: widget.enabled,
    keyboardType: const TextInputType.numberWithOptions(decimal: true),
    inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
    onChanged: widget.onChanged,
    suffix: TextButton(
      onPressed: widget.enabled ? widget.onExact : null,
      child: const Text('Exact'),
    ),
  );
}

class _QuickCash extends StatelessWidget {
  const _QuickCash({
    required this.total,
    required this.enabled,
    required this.onPick,
  });

  final Money total;
  final bool enabled;
  final ValueChanged<Money> onPick;

  /// The next round amounts above the total (10, 50, 100, 500, 2000 steps).
  List<Money> _choices() {
    final unit = 10 * _pow10(total.decimalPlaces) ~/ 10;
    final whole = total.minorUnits;
    final result = <int>{};
    for (final step in const [10, 50, 100, 500, 2000]) {
      final stepMinor = step * unit ~/ 1;
      final rounded = ((whole + stepMinor - 1) ~/ stepMinor) * stepMinor;
      if (rounded > whole) {
        result.add(rounded);
      }
    }
    final sorted = result.toList()..sort();
    return [
      for (final minor in sorted.take(4))
        Money.fromMinor(
          minor,
          currencyCode: total.currencyCode,
          decimalPlaces: total.decimalPlaces,
        ),
    ];
  }

  int _pow10(int n) {
    var v = 1;
    for (var i = 0; i < n; i++) {
      v *= 10;
    }
    return v;
  }

  @override
  Widget build(BuildContext context) {
    final choices = _choices();
    if (choices.isEmpty) {
      return const SizedBox.shrink();
    }
    return Wrap(
      spacing: AppSpacing.s8,
      children: [
        for (final amount in choices)
          ActionChip(
            key: Key('pos_quick_${amount.minorUnits}'),
            label: Text(posMoney(amount)),
            onPressed: enabled ? () => onPick(amount) : null,
          ),
      ],
    );
  }
}

class _Callout extends StatelessWidget {
  const _Callout({required this.icon, required this.text, super.key});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      margin: const EdgeInsets.only(top: AppSpacing.s8),
      padding: const EdgeInsets.all(AppSpacing.s12),
      decoration: BoxDecoration(
        color: theme.colorScheme.secondaryContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(icon, color: theme.colorScheme.onSecondaryContainer),
          AppSpacing.hGap12,
          Expanded(
            child: Text(
              text,
              style: theme.textTheme.titleSmall?.copyWith(
                color: theme.colorScheme.onSecondaryContainer,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The sale is saved: receipt preview and the actions.
class _Done extends StatefulWidget {
  const _Done({required this.receiptDocument});

  final Future<ReceiptDocument?> Function() receiptDocument;

  @override
  State<_Done> createState() => _DoneState();
}

class _DoneState extends State<_Done> {
  late final Future<ReceiptDocument?> _document = widget.receiptDocument();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final state = context.watch<PosCheckoutCubit>().state;
    final checkout = context.read<PosCheckoutCubit>();
    final receipt = state.receipt!;
    final printing = state.printStatus == PosPrintStatus.printing;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Icon(
              Icons.check_circle,
              color: theme.colorScheme.primary,
              size: 32,
            ),
            AppSpacing.hGap12,
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Sale completed', style: theme.textTheme.titleLarge),
                  Text(
                    '${receipt.invoice.displayNumber} · ${posMoney(receipt.invoice.totals.total)}',
                    key: const Key('pos_done_number'),
                    style: theme.textTheme.bodyMedium,
                  ),
                ],
              ),
            ),
          ],
        ),
        if (receipt.change.isPositive)
          _Callout(
            icon: Icons.currency_exchange,
            text: 'Change given: ${posMoney(receipt.change)}',
          ),
        AppSpacing.gap12,
        FutureBuilder<ReceiptDocument?>(
          future: _document,
          builder: (context, snapshot) {
            final document = snapshot.data;
            if (document == null) {
              return const SizedBox(
                height: 80,
                child: Center(child: CircularProgressIndicator()),
              );
            }
            return ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 360),
              child: SingleChildScrollView(
                child: ReceiptPreview(document: document),
              ),
            );
          },
        ),
        if (state.printMessage != null)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.s8),
            child: Text(
              state.printMessage!,
              key: const Key('pos_print_message'),
              style: TextStyle(
                color: state.printStatus == PosPrintStatus.failed
                    ? theme.colorScheme.error
                    : theme.colorScheme.primary,
              ),
            ),
          ),
        if (state.printStatus == PosPrintStatus.failed)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.s4),
            child: Text(
              'The sale is saved. You can print again or share the receipt.',
              style: theme.textTheme.bodySmall,
            ),
          ),
        AppSpacing.gap16,
        Row(
          children: [
            Expanded(
              child: AppButton(
                key: const Key('pos_print_receipt'),
                label: state.printStatus == PosPrintStatus.failed
                    ? 'Try again'
                    : 'Print',
                icon: Icons.print_outlined,
                variant: AppButtonVariant.secondary,
                loading: printing,
                onPressed: checkout.printReceipt,
              ),
            ),
            AppSpacing.hGap12,
            Expanded(
              child: AppButton(
                key: const Key('pos_share_receipt'),
                label: 'Share PDF',
                icon: Icons.ios_share,
                variant: AppButtonVariant.secondary,
                onPressed: checkout.shareReceipt,
              ),
            ),
          ],
        ),
        AppSpacing.gap12,
        AppButton(
          key: const Key('pos_new_sale'),
          label: 'New sale',
          icon: Icons.add_shopping_cart,
          expand: true,
          onPressed: () => Navigator.of(context).pop(),
        ),
      ],
    );
  }
}
