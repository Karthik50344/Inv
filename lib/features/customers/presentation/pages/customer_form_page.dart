import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:inventrix/app/theme/app_spacing.dart';
import 'package:inventrix/features/customers/presentation/bloc/customer_form_cubit.dart';
import 'package:inventrix/features/products/presentation/bloc/product_form_state.dart';
import 'package:inventrix/shared/presentation/view_status.dart';
import 'package:inventrix/shared/presentation/widgets/app_widgets.dart';
import 'package:inventrix/shared/presentation/widgets/party_form_fields.dart';
import 'package:inventrix/shared/presentation/widgets/app_shortcut.dart';
import 'package:material_ui/material_ui.dart';

/// Create/edit customer form. Pops with `true` after a successful save.
class CustomerFormPage extends StatefulWidget {
  /// Creates the form; pass [customerId] to edit. Provide a [CustomerFormCubit]
  /// above it.
  const CustomerFormPage({this.customerId, super.key});

  /// Customer being edited, or `null` to create.
  final String? customerId;

  @override
  State<CustomerFormPage> createState() => _CustomerFormPageState();
}

class _CustomerFormPageState extends State<CustomerFormPage> {
  final _formKey = GlobalKey<FormState>();
  final PartyFormControllers _controllers = PartyFormControllers();
  bool _populated = false;

  @override
  void dispose() {
    _controllers.dispose();
    super.dispose();
  }

  void _populate(CustomerFormState state) {
    final existing = state.customer;
    if (_populated || existing == null) {
      return;
    }
    _populated = true;
    _controllers.fill(
      name: existing.name,
      phone: existing.phone,
      email: existing.email,
      address: existing.address,
      city: existing.city,
      state: existing.state,
      postalCode: existing.postalCode,
      taxId: existing.taxId,
      notes: existing.notes,
      openingBalance: existing.openingBalance.isZero
          ? ''
          : existing.openingBalance.toPlainString(),
    );
  }

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<CustomerFormCubit, CustomerFormState>(
      listenWhen: (previous, current) =>
          previous.loadStatus != current.loadStatus ||
          previous.submitStatus != current.submitStatus ||
          (current.message != null && current.message != previous.message),
      listener: (context, state) {
        if (state.loadStatus == FormLoadStatus.ready) {
          setState(() => _populate(state));
        }
        if (state.submitStatus == SubmitStatus.success) {
          context.pop(true);
          return;
        }
        if (state.message != null && state.loadStatus == FormLoadStatus.ready) {
          showAppMessage(context, state.message!);
        }
      },
      builder: (context, state) {
        final cubit = context.read<CustomerFormCubit>();
        final editing = widget.customerId != null;
        void save() {
          if (state.submitStatus == SubmitStatus.submitting) return;
          if (_formKey.currentState?.validate() ?? false) {
            cubit.submit(_controllers.toDraft());
          }
        }

        return Scaffold(
          appBar: AppAppBar(title: editing ? 'Edit customer' : 'New customer'),
          body: switch (state.loadStatus) {
            FormLoadStatus.loading => const LoadingIndicator(),
            FormLoadStatus.notFound => const EmptyState(
              icon: Icons.search_off,
              title: 'Customer not found',
              message: 'It may have been removed or the link is invalid.',
            ),
            FormLoadStatus.failure => ErrorState(
              message: state.message ?? 'Could not load the form.',
              onRetry: () => cubit.load(customerId: widget.customerId),
            ),
            FormLoadStatus.ready => AppShortcut(
              letter: LogicalKeyboardKey.keyS,
              onInvoke: save,
              child: Form(
                key: _formKey,
                child: AppContentWidth(
                  maxWidth: 900,
                  child: ListView(
                    padding: const EdgeInsets.all(AppSpacing.s16),
                    children: [
                      PartyFormFields(
                        controllers: _controllers,
                        fieldErrors: state.fieldErrors,
                        currencyCode: state.currency?.currencyCode ?? '',
                        openingBalanceHint: 'Positive: amount the customer owes you. Negative: a credit.',
                      ),
                      AppButton(
                        key: const Key('save_customer'),
                        label: 'Save',
                        icon: Icons.check,
                        expand: true,
                        loading: state.submitStatus == SubmitStatus.submitting,
                        onPressed: save,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          },
        );
      },
    );
  }
}
