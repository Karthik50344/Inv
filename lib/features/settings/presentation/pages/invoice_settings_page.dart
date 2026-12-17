import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:inventrix/app/theme/app_spacing.dart';
import 'package:inventrix/features/settings/presentation/bloc/settings_cubit.dart';
import 'package:inventrix/features/settings/presentation/bloc/settings_state.dart';
import 'package:inventrix/shared/domain/value_objects/invoice_template.dart';
import 'package:inventrix/shared/presentation/widgets/app_widgets.dart';
import 'package:material_ui/material_ui.dart';

/// Chooses the invoice template and the text printed at its foot.
class InvoiceSettingsPage extends StatefulWidget {
  /// Creates the page.
  const InvoiceSettingsPage({super.key});

  @override
  State<InvoiceSettingsPage> createState() => _InvoiceSettingsPageState();
}

class _InvoiceSettingsPageState extends State<InvoiceSettingsPage> {
  late final TextEditingController _terms;
  late final TextEditingController _bank;

  @override
  void initState() {
    super.initState();
    final prefs = context.read<SettingsCubit>().state.preferences;
    _terms = TextEditingController(text: prefs.invoiceTerms);
    _bank = TextEditingController(text: prefs.invoiceBankDetails);
  }

  @override
  void dispose() {
    _terms.dispose();
    _bank.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final cubit = context.read<SettingsCubit>();
    await cubit.setInvoiceText(terms: _terms.text, bankDetails: _bank.text);
    if (!mounted) {
      return;
    }
    final saved = cubit.state.preferences;
    showAppMessage(
      context,
      saved.invoiceTerms == _terms.text.trim() &&
              saved.invoiceBankDetails == _bank.text.trim()
          ? 'Invoice settings saved.'
          : 'Could not save the invoice settings.',
    );
  }

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<SettingsCubit, SettingsState>(
      builder: (context, state) => Scaffold(
        appBar: const AppAppBar(title: 'Invoice settings'),
        body: AppContentWidth(
          child: ListView(
            padding: const EdgeInsets.all(AppSpacing.s16),
            children: [
              const Text('Template'),
              for (final template in InvoiceTemplate.values)
                ListTile(
                  key: Key('invoice_template_${template.name}'),
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    state.preferences.invoiceTemplate == template
                        ? Icons.radio_button_checked
                        : Icons.radio_button_off,
                  ),
                  title: Text(template.label),
                  subtitle: Text(template.description),
                  onTap: () => context
                      .read<SettingsCubit>()
                      .setInvoiceTemplate(template),
                ),
              const SizedBox(height: AppSpacing.s16),
              TextField(
                key: const Key('invoice_terms'),
                controller: _terms,
                minLines: 3,
                maxLines: 6,
                maxLength: 600,
                decoration: const InputDecoration(
                  labelText: 'Terms and instructions',
                  hintText: '1. Goods once sold will not be taken back.',
                ),
              ),
              TextField(
                key: const Key('invoice_bank'),
                controller: _bank,
                minLines: 3,
                maxLines: 5,
                maxLength: 300,
                decoration: const InputDecoration(
                  labelText: 'Bank details',
                  hintText: 'Account name, bank, account no., IFSC',
                ),
              ),
              FilledButton(onPressed: _save, child: const Text('Save text')),
            ],
          ),
        ),
      ),
    );
  }
}
