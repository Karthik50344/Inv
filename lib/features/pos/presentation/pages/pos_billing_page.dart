import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:inventrix/app/router/route_names.dart';
import 'package:inventrix/app/router/route_paths.dart';
import 'package:inventrix/app/theme/app_spacing.dart';
import 'package:inventrix/features/customers/domain/entities/customer.dart';
import 'package:inventrix/features/pos/presentation/bloc/pos_cart_cubit.dart';
import 'package:inventrix/features/pos/presentation/bloc/pos_checkout_cubit.dart';
import 'package:inventrix/features/pos/presentation/bloc/pos_reprint_cubit.dart';
import 'package:inventrix/features/pos/presentation/widgets/hardware_scanner_listener.dart';
import 'package:inventrix/features/pos/presentation/widgets/pos_recent_sales_sheet.dart';
import 'package:inventrix/shared/domain/value_objects/money.dart';
import 'package:inventrix/features/pos/presentation/widgets/assign_barcode_sheet.dart';
import 'package:inventrix/features/pos/presentation/widgets/pos_cart_panel.dart';
import 'package:inventrix/features/pos/presentation/widgets/pos_checkout_sheet.dart';
import 'package:inventrix/features/pos/presentation/widgets/pos_format.dart';
import 'package:inventrix/features/pos/presentation/widgets/pos_scanner_panel.dart';
import 'package:inventrix/features/pos/presentation/widgets/pos_search_panel.dart';
import 'package:inventrix/features/pos/presentation/widgets/pos_totals_card.dart';
import 'package:inventrix/shared/presentation/view_status.dart';
import 'package:inventrix/shared/presentation/widgets/app_widgets.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

/// The fast billing screen: scan or search, review the cart, take payment,
/// print the receipt.
///
/// Phones get one column with the totals and the charge button pinned at the
/// bottom; wide screens get scanning on the left and the bill on the right.
class PosBillingPage extends StatefulWidget {
  /// Creates the page.
  const PosBillingPage({super.key});

  @override
  State<PosBillingPage> createState() => _PosBillingPageState();
}

class _PosBillingPageState extends State<PosBillingPage> {
  static const double _wideBreakpoint = 900;

  final GlobalKey<PosScannerPanelState> _scanner =
      GlobalKey<PosScannerPanelState>();
  final TextEditingController _search = TextEditingController();
  Timer? _clockTimer;
  DateTime _now = DateTime.now();
  int _lastNotice = 0;

  @override
  void initState() {
    super.initState();
    _clockTimer = Timer.periodic(const Duration(seconds: 20), (_) {
      if (mounted) {
        setState(() => _now = DateTime.now());
      }
    });
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    _search.dispose();
    super.dispose();
  }

  /// Runs [action] (a screen or sheet that covers the POS screen) with the
  /// camera switched off, and switches it on again afterwards.
  Future<T> _withCameraPaused<T>(Future<T> Function() action) async {
    await _scanner.currentState?.pauseCamera();
    try {
      return await action();
    } finally {
      if (mounted) {
        await _scanner.currentState?.resumeCamera();
      }
    }
  }

  void _onNotice(BuildContext context, PosCartState state) {
    final notice = state.notice;
    if (notice == null || notice.serial == _lastNotice) {
      return;
    }
    _lastNotice = notice.serial;
    if (!state.settings.scanFeedback) {
      return;
    }
    if (notice.kind == PosNoticeKind.added) {
      HapticFeedback.lightImpact();
      SystemSound.play(SystemSoundType.click);
    } else {
      HapticFeedback.heavyImpact();
    }
  }

  Future<void> _assign(BuildContext context, String code) {
    final cart = context.read<PosCartCubit>();
    return _withCameraPaused(
      () => showAssignBarcodeSheet(
        context,
        code: code,
        search: cart.findProducts,
        assign: (productId) => cart.assignBarcode(productId, code),
      ),
    );
  }

  Future<void> _checkout(BuildContext context) async {
    final cart = context.read<PosCartCubit>();
    final checkout = context.read<PosCheckoutCubit>();
    if (!cart.state.canCheckout) {
      return;
    }
    final completed = await _withCameraPaused(
      () => showPosCheckoutSheet(
        context,
        cart: cart,
        checkout: checkout,
        receiptDocument: checkout.receiptDocument,
      ),
    );
    if (completed) {
      _search.clear();
      await cart.startNewSale();
    }
  }

  Future<void> _clear(BuildContext context) async {
    final cart = context.read<PosCartCubit>();
    if (cart.state.isEmpty) {
      return;
    }
    final confirmed = await showConfirmationDialog(
      context,
      title: 'Clear the cart?',
      message:
          'All ${cart.state.lineCount} items will be removed from this bill.',
      confirmLabel: 'Clear',
      destructive: true,
    );
    if (confirmed) {
      _search.clear();
      await cart.clear();
    }
  }

  Future<void> _editLine(BuildContext context, String key) async {
    final cart = context.read<PosCartCubit>();
    final line = cart.state.lines.where((l) => l.key == key).firstOrNull;
    if (line == null) {
      return;
    }
    await _withCameraPaused(
      () => showPosLineEditSheet(
        context,
        line: line,
        allowPriceEdit: cart.state.settings.allowPriceEdit,
        onSave:
            ({
              required quantity,
              required unitPrice,
              required discountKind,
              required discountValue,
            }) => cart.updateLine(
              key,
              quantity: quantity,
              unitPrice: unitPrice,
              discountKind: discountKind,
              discountValue: discountValue,
            ),
      ),
    );
  }

  Future<void> _pickCustomer(BuildContext context) async {
    final cart = context.read<PosCartCubit>();
    await _withCameraPaused(
      () => showAppBottomSheet<void>(
        context: context,
        title: 'Customer',
        builder: (sheet) => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              key: const Key('pos_customer_walk_in'),
              leading: const Icon(Icons.person_outline),
              title: const Text(Customer.walkInName),
              subtitle: const Text('No details needed'),
              selected: cart.state.customerId == null,
              onTap: () {
                cart.setCustomer(null);
                Navigator.of(sheet).pop();
              },
            ),
            const Divider(height: 1),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 360),
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final c in cart.state.customers)
                    ListTile(
                      key: Key('pos_customer_${c.id}'),
                      leading: const Icon(Icons.person),
                      title: Text(c.name),
                      subtitle: c.phone == null ? null : Text(c.phone!),
                      selected: cart.state.customerId == c.id,
                      onTap: () {
                        cart.setCustomer(c.id);
                        Navigator.of(sheet).pop();
                      },
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _recentSales(BuildContext context, PosCartState state) async {
    final cubit = context.read<PosReprintCubit>()..load();
    final currency = state.currency;
    await _withCameraPaused(
      () => showPosRecentSalesSheet(
        context,
        cubit: cubit,
        formatTotal: (minor) => currency == null
            ? '$minor'
            : posMoney(
                Money.fromMinor(
                  minor,
                  currencyCode: currency.currencyCode,
                  decimalPlaces: currency.decimalPlaces,
                ),
              ),
      ),
    );
    cubit.back();
  }

  Future<void> _openSettings(BuildContext context) async {
    final cart = context.read<PosCartCubit>();
    await _withCameraPaused(
      () => context.pushNamed<void>(RouteNames.settingsPos),
    );
    await cart.reloadSettings();
  }

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<PosCartCubit, PosCartState>(
      listener: _onNotice,
      builder: (context, state) {
        if (state.status == ViewStatus.loading) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }
        if (state.status == ViewStatus.failure) {
          return Scaffold(
            appBar: AppBar(title: const Text('POS Billing')),
            body: ErrorState(
              message: state.error ?? 'POS billing could not be opened.',
              onRetry: context.read<PosCartCubit>().load,
            ),
          );
        }
        return PopScope(
          // With nothing to pop to, a system Back would close the app.
          canPop: state.isEmpty && context.canPop(),
          onPopInvokedWithResult: (didPop, _) async {
            if (!didPop) {
              await _requestLeave(context, state);
            }
          },
          child: HardwareScannerListener(
            enabled: defaultTargetPlatform == TargetPlatform.windows,
            onScan: context.read<PosCartCubit>().submitCode,
            child: Scaffold(
            appBar: _header(context, state),
            body: LayoutBuilder(
              builder: (context, box) => box.maxWidth >= _wideBreakpoint
                  ? _wide(context, state)
                  : _narrow(context, state),
            ),
          ),
          ),
        );
      },
    );
  }

  /// Leaves the screen: back to where it was opened from, or to Sales when
  /// it was opened without a previous screen (from the More list).
  void _leave(BuildContext context) {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(RoutePaths.sales);
    }
  }

  Future<void> _requestLeave(BuildContext context, PosCartState state) async {
    if (!state.isEmpty) {
      final leave = await showConfirmationDialog(
        context,
        title: 'Leave POS billing?',
        message: 'The bill in progress will be discarded.',
        confirmLabel: 'Leave',
        destructive: true,
      );
      if (!leave || !context.mounted) {
        return;
      }
    }
    _leave(context);
  }

  PreferredSizeWidget _header(BuildContext context, PosCartState state) {
    final theme = Theme.of(context);
    final when = DateFormat('EEE d MMM yyyy · h:mm a').format(_now);
    return AppBar(
      toolbarHeight: 64,
      automaticallyImplyLeading: false,
      leading: IconButton(
        key: const Key('pos_back'),
        tooltip: 'Back',
        icon: const Icon(Icons.arrow_back),
        onPressed: () => _requestLeave(context, state),
      ),
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            state.businessName.isEmpty ? 'POS Billing' : state.businessName,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.titleMedium,
          ),
          Text(
            'POS Billing · $when'
            '${state.nextNumber == null ? '' : ' · Next ${state.nextNumber}'}',
            key: const Key('pos_header_subtitle'),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall,
          ),
        ],
      ),
      actions: [
        IconButton(
          key: const Key('pos_recent_sales'),
          tooltip: 'Recent sales',
          icon: const Icon(Icons.receipt_long_outlined),
          onPressed: () => _recentSales(context, state),
        ),
        IconButton(
          key: const Key('pos_clear_cart'),
          tooltip: 'Clear the cart',
          icon: const Icon(Icons.remove_shopping_cart_outlined),
          onPressed: state.isEmpty ? null : () => _clear(context),
        ),
        IconButton(
          key: const Key('pos_settings'),
          tooltip: 'POS settings',
          icon: const Icon(Icons.settings_outlined),
          onPressed: () => _openSettings(context),
        ),
      ],
    );
  }

  Widget _scannerBlock(
    BuildContext context,
    PosCartState state, {
    required double height,
    required bool autofocus,
  }) {
    final cart = context.read<PosCartCubit>();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PosScannerPanel(
          key: _scanner,
          height: height,
          autoStart: state.settings.autoStartCamera,
          paused: state.scannerPaused,
          autofocusManual: autofocus,
          onPausedChanged: (paused) => cart.setScannerPaused(paused: paused),
          onCode: cart.onScan,
          onManualCode: cart.submitCode,
        ),
        _NoticeBanner(
          notice: state.notice,
          onAssign: (code) => _assign(context, code),
        ),
      ],
    );
  }

  Widget _searchBlock(BuildContext context, PosCartState state) {
    final cart = context.read<PosCartCubit>();
    return PosSearchPanel(
      controller: _search,
      query: state.query,
      results: state.results,
      searching: state.searching,
      recent: state.recent,
      onQueryChanged: cart.search,
      onPick: (product) {
        cart.addProduct(product);
        _search.clear();
        cart.search('');
      },
    );
  }

  Widget _customerBar(BuildContext context, PosCartState state) => Padding(
    padding: const EdgeInsets.only(bottom: AppSpacing.s8),
    child: Align(
      alignment: Alignment.centerLeft,
      child: ActionChip(
        key: const Key('pos_customer'),
        avatar: const Icon(Icons.person_outline, size: 18),
        label: Text(state.customer?.name ?? Customer.walkInName),
        onPressed: () => _pickCustomer(context),
      ),
    ),
  );

  Widget _cartList(BuildContext context, PosCartState state) {
    final cart = context.read<PosCartCubit>();
    return PosCartList(
      lines: state.lines,
      onIncrement: cart.increment,
      onDecrement: cart.decrement,
      onRemove: cart.remove,
      onEdit: (key) => _editLine(context, key),
    );
  }

  Widget _chargeBar(BuildContext context, PosCartState state) {
    final totals = state.totals;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (totals != null)
          PosTotalsCard(
            totals: totals,
            taxSummary: state.taxSummary,
            compact: MediaQuery.sizeOf(context).width < _wideBreakpoint,
          ),
        AppSpacing.gap8,
        AppButton(
          key: const Key('pos_charge'),
          label: state.canCheckout
              ? 'Charge ${posMoney(totals!.total)}'
              : 'Charge',
          icon: Icons.payments_outlined,
          expand: true,
          onPressed: state.canCheckout ? () => _checkout(context) : null,
        ),
      ],
    );
  }

  Widget _narrow(BuildContext context, PosCartState state) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.s16,
            AppSpacing.s8,
            AppSpacing.s16,
            0,
          ),
          child: Column(
            children: [
              _scannerBlock(context, state, height: 160, autofocus: false),
              AppSpacing.gap8,
              _searchBlock(context, state),
            ],
          ),
        ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AppSpacing.gap8,
                _customerBar(context, state),
                Expanded(child: _cartList(context, state)),
              ],
            ),
          ),
        ),
        Material(
          elevation: 8,
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.s12),
              child: _chargeBar(context, state),
            ),
          ),
        ),
      ],
    );
  }

  Widget _wide(BuildContext context, PosCartState state) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          flex: 5,
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpacing.s16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _scannerBlock(context, state, height: 280, autofocus: true),
                AppSpacing.gap16,
                _searchBlock(context, state),
              ],
            ),
          ),
        ),
        const VerticalDivider(width: 1),
        Expanded(
          flex: 4,
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.s16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _customerBar(context, state),
                Expanded(child: _cartList(context, state)),
                AppSpacing.gap8,
                _chargeBar(context, state),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// The result of the last scan: what was added, or what went wrong (with the
/// "assign this barcode" shortcut for an unknown code).
class _NoticeBanner extends StatelessWidget {
  const _NoticeBanner({required this.notice, required this.onAssign});

  final PosNotice? notice;
  final ValueChanged<String> onAssign;

  @override
  Widget build(BuildContext context) {
    final notice = this.notice;
    if (notice == null) {
      return const SizedBox(height: AppSpacing.s8);
    }
    final theme = Theme.of(context);
    final good = notice.kind == PosNoticeKind.added;
    final color = good ? theme.colorScheme.primary : theme.colorScheme.error;
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.s8),
      child: Row(
        key: Key('pos_notice_${notice.serial}'),
        children: [
          Icon(
            good ? Icons.check_circle_outline : Icons.error_outline,
            color: color,
            size: 20,
          ),
          AppSpacing.hGap8,
          Expanded(
            child: Text(
              notice.message,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodyMedium?.copyWith(color: color),
            ),
          ),
          if (notice.unknownCode != null)
            TextButton(
              key: const Key('pos_assign_barcode'),
              onPressed: () => onAssign(notice.unknownCode!),
              child: const Text('Assign'),
            ),
        ],
      ),
    );
  }
}
