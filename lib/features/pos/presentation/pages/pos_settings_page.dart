import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:inventrix/app/theme/app_spacing.dart';
import 'package:inventrix/features/pos/domain/entities/pos_settings.dart';
import 'package:inventrix/features/pos/presentation/bloc/pos_settings_cubit.dart';
import 'package:inventrix/features/settings/presentation/widgets/settings_tiles.dart';
import 'package:inventrix/shared/presentation/snackbar.dart';
import 'package:inventrix/shared/presentation/view_status.dart';
import 'package:inventrix/shared/presentation/widgets/app_widgets.dart';
import 'package:material_ui/material_ui.dart';

/// Settings of the POS billing mode: receipts, scanner, till rules and the
/// receipt printer.
class PosSettingsPage extends StatefulWidget {
  /// Creates the page.
  const PosSettingsPage({super.key});

  @override
  State<PosSettingsPage> createState() => _PosSettingsPageState();
}

class _PosSettingsPageState extends State<PosSettingsPage> {
  final TextEditingController _footer = TextEditingController();
  final TextEditingController _cashier = TextEditingController();
  final TextEditingController _host = TextEditingController();
  final TextEditingController _port = TextEditingController();
  bool _filled = false;

  @override
  void dispose() {
    _footer.dispose();
    _cashier.dispose();
    _host.dispose();
    _port.dispose();
    super.dispose();
  }

  void _fill(PosSettings s) {
    if (_filled) {
      return;
    }
    _filled = true;
    _footer.text = s.receiptFooter;
    _cashier.text = s.cashierName;
    _host.text = s.printer.kind == PrinterKind.network ? s.printer.address : '';
    _port.text = '${s.printer.port}';
  }

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<PosSettingsCubit>();
    return BlocConsumer<PosSettingsCubit, PosSettingsState>(
      listenWhen: (a, b) =>
          a.messageSerial != b.messageSerial && b.message != null,
      listener: (context, state) => showAppMessage(
        context,
        state.message!,
        type: state.messageIsError
            ? AppMessageType.error
            : AppMessageType.success,
      ),
      builder: (context, state) {
        if (state.status == ViewStatus.loading) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }
        _fill(state.settings);
        final s = state.settings;
        return Scaffold(
          appBar: const AppAppBar(title: 'POS settings'),
          body: AppContentWidth(
            child: ListView(
              padding: const EdgeInsets.all(AppSpacing.s16),
              children: [
                SettingsGroup(
                  title: 'Billing',
                  children: [
                    _Padded(
                      child: AppDropdown<BillingMode>(
                        label: 'Default billing mode',
                        value: s.billingMode,
                        items: [
                          for (final m in BillingMode.values)
                            AppDropdownItem(value: m, label: m.label),
                        ],
                        onChanged: (m) => cubit.change(
                          (c) => c.copyWith(
                            billingMode: m ?? BillingMode.detailed,
                          ),
                        ),
                      ),
                    ),
                    SwitchListTile(
                      key: const Key('pos_set_price_edit'),
                      title: const Text('Allow price and discount changes'),
                      subtitle: const Text(
                        'Edit a line\'s unit price or discount at the till',
                      ),
                      value: s.allowPriceEdit,
                      onChanged: (v) =>
                          cubit.change((c) => c.copyWith(allowPriceEdit: v)),
                    ),
                  ],
                ),
                SettingsGroup(
                  title: 'Receipt',
                  children: [
                    _Padded(
                      child: AppDropdown<ReceiptWidth>(
                        label: 'Paper width',
                        value: s.receiptWidth,
                        items: [
                          for (final w in ReceiptWidth.values)
                            AppDropdownItem(
                              value: w,
                              label: '${w.label} (${w.columns} characters)',
                            ),
                        ],
                        onChanged: (w) => cubit.change(
                          (c) =>
                              c.copyWith(receiptWidth: w ?? ReceiptWidth.mm80),
                        ),
                      ),
                    ),
                    SwitchListTile(
                      title: const Text('Show business address'),
                      value: s.showBusinessAddress,
                      onChanged: (v) => cubit.change(
                        (c) => c.copyWith(showBusinessAddress: v),
                      ),
                    ),
                    SwitchListTile(
                      title: const Text('Show business phone'),
                      value: s.showBusinessPhone,
                      onChanged: (v) =>
                          cubit.change((c) => c.copyWith(showBusinessPhone: v)),
                    ),
                    SwitchListTile(
                      title: const Text('Show GSTIN / tax ID'),
                      value: s.showTaxId,
                      onChanged: (v) =>
                          cubit.change((c) => c.copyWith(showTaxId: v)),
                    ),
                    _Padded(
                      child: AppTextField(
                        key: const Key('pos_set_footer'),
                        controller: _footer,
                        label: 'Footer message',
                        maxLength: PosSettings.maxFooterLength,
                        onSubmitted: (v) =>
                            cubit.change((c) => c.copyWith(receiptFooter: v)),
                      ),
                    ),
                    _Padded(
                      child: AppTextField(
                        key: const Key('pos_set_cashier'),
                        controller: _cashier,
                        label: 'Cashier name (printed on receipts)',
                        maxLength: PosSettings.maxCashierLength,
                        onSubmitted: (v) =>
                            cubit.change((c) => c.copyWith(cashierName: v)),
                      ),
                    ),
                    _Padded(
                      child: AppButton(
                        key: const Key('pos_set_save_text'),
                        label: 'Save footer and cashier',
                        variant: AppButtonVariant.secondary,
                        onPressed: () => cubit.change(
                          (c) => c.copyWith(
                            receiptFooter: _footer.text,
                            cashierName: _cashier.text,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                SettingsGroup(
                  title: 'Scanner',
                  children: [
                    SwitchListTile(
                      key: const Key('pos_set_auto_camera'),
                      title: const Text('Start the camera automatically'),
                      value: s.autoStartCamera,
                      onChanged: (v) =>
                          cubit.change((c) => c.copyWith(autoStartCamera: v)),
                    ),
                    SwitchListTile(
                      title: const Text('Vibrate and click on each scan'),
                      value: s.scanFeedback,
                      onChanged: (v) =>
                          cubit.change((c) => c.copyWith(scanFeedback: v)),
                    ),
                    _Padded(
                      child: AppDropdown<int>(
                        label: 'Ignore the same code for',
                        value: s.sameCodeCooldownMs,
                        items: [
                          for (final ms in PosSettings.cooldownChoices)
                            AppDropdownItem(
                              value: ms,
                              label: '${ms / 1000} seconds',
                            ),
                        ],
                        onChanged: (ms) => cubit.change(
                          (c) => c.copyWith(
                            sameCodeCooldownMs:
                                ms ?? PosSettings.defaultCooldownMs,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                SettingsGroup(
                  title: 'Receipt printer',
                  children: [
                    _Padded(
                      child: AppDropdown<PrinterKind>(
                        label: 'Printer type',
                        value: s.printer.kind,
                        items: [
                          for (final k in PrinterKind.values)
                            AppDropdownItem(value: k, label: k.label),
                        ],
                        onChanged: (k) => cubit.change(
                          (c) => c.copyWith(
                            printer: c.printer.copyWith(
                              kind: k ?? PrinterKind.none,
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (s.printer.kind == PrinterKind.bluetooth)
                      _bluetooth(context, state),
                    if (s.printer.kind == PrinterKind.network)
                      _network(context, state),
                    if (s.printer.kind == PrinterKind.system)
                      const _Padded(
                        child: Text(
                          'Receipts open the system print dialog, so any printer '
                          'the phone knows (USB, Wi-Fi, AirPrint) can be used.',
                        ),
                      ),
                    if (s.printer.kind == PrinterKind.none)
                      const _Padded(
                        child: Text(
                          'No printer is set up. Receipts can still be shared as '
                          'a PDF after each sale.',
                        ),
                      ),
                    if (s.printer.isDirect)
                      SwitchListTile(
                        key: const Key('pos_set_auto_print'),
                        title: const Text(
                          'Print automatically after each sale',
                        ),
                        value: s.autoPrint,
                        onChanged: (v) =>
                            cubit.change((c) => c.copyWith(autoPrint: v)),
                      ),
                    if (s.printer.isDirect)
                      SwitchListTile(
                        title: const Text('Cut the paper after printing'),
                        subtitle: const Text(
                          'Turn off if the printer has no cutter',
                        ),
                        value: s.cutPaper,
                        onChanged: (v) =>
                            cubit.change((c) => c.copyWith(cutPaper: v)),
                      ),
                    if (s.printer.isConfigured)
                      _Padded(
                        child: AppButton(
                          key: const Key('pos_set_test_print'),
                          label: 'Print a test page',
                          icon: Icons.print_outlined,
                          variant: AppButtonVariant.secondary,
                          loading: state.testing,
                          onPressed: cubit.testPrint,
                        ),
                      ),
                  ],
                ),
                AppSpacing.gap24,
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _bluetooth(BuildContext context, PosSettingsState state) {
    final cubit = context.read<PosSettingsCubit>();
    final printer = state.settings.printer;
    return _Padded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            printer.address.isEmpty
                ? 'No printer chosen.'
                : 'Selected: ${printer.displayName} (${printer.address})',
          ),
          AppSpacing.gap8,
          AppButton(
            key: const Key('pos_set_find_bluetooth'),
            label: 'Choose a paired printer',
            icon: Icons.bluetooth_searching,
            variant: AppButtonVariant.secondary,
            loading: state.listingDevices,
            onPressed: cubit.listBluetoothPrinters,
          ),
          for (final d in state.devices)
            ListTile(
              key: Key('pos_bt_${d.address}'),
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.print_outlined),
              title: Text(d.name),
              subtitle: Text(d.address),
              selected: d.address == printer.address,
              onTap: () => cubit.chooseBluetoothPrinter(d),
            ),
          const Text(
            'Pair the printer in the phone\'s Bluetooth settings first, then '
            'choose it here.',
          ),
        ],
      ),
    );
  }

  Widget _network(BuildContext context, PosSettingsState state) {
    final cubit = context.read<PosSettingsCubit>();
    return _Padded(
      child: Column(
        children: [
          AppTextField(
            key: const Key('pos_set_host'),
            controller: _host,
            label: 'Printer address (IP or name)',
            keyboardType: TextInputType.url,
          ),
          AppSpacing.gap8,
          AppTextField(
            key: const Key('pos_set_port'),
            controller: _port,
            label: 'Port',
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          ),
          AppSpacing.gap8,
          AppButton(
            key: const Key('pos_set_save_network'),
            label: 'Save printer',
            variant: AppButtonVariant.secondary,
            onPressed: () {
              final port = int.tryParse(_port.text.trim());
              cubit.change(
                (c) => c.copyWith(
                  printer: c.printer.copyWith(
                    kind: PrinterKind.network,
                    address: _host.text.trim(),
                    name: _host.text.trim(),
                    port: port != null && port > 0 && port < 65536
                        ? port
                        : PrinterConfig.defaultPort,
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

class _Padded extends StatelessWidget {
  const _Padded({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(AppSpacing.s16),
    child: SizedBox(width: double.infinity, child: child),
  );
}
