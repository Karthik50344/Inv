import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:inventrix/app/theme/app_spacing.dart';
import 'package:inventrix/features/pos/domain/services/scan_code_resolver.dart';
import 'package:inventrix/features/pos/presentation/widgets/pos_scanner_panel.dart';
import 'package:inventrix/features/products/domain/entities/product.dart';
import 'package:inventrix/features/products/presentation/bloc/product_barcode_cubit.dart';
import 'package:inventrix/shared/presentation/widgets/app_widgets.dart';
import 'package:material_ui/material_ui.dart';

/// "Assign barcode" / "Change barcode" for the product detail page: type it,
/// paste it, use a keyboard scanner, or scan it with the camera. Only the
/// barcode changes; a barcode another product already has is refused.
class ProductBarcodeAction extends StatelessWidget {
  /// Creates the action.
  const ProductBarcodeAction({
    required this.product,
    required this.onChanged,
    super.key,
  });

  /// The product.
  final Product product;

  /// Called after the barcode was saved (reload the page).
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final has = product.barcode != null;
    return Align(
      alignment: Alignment.centerLeft,
      child: Padding(
        padding: const EdgeInsets.only(top: AppSpacing.s8),
        child: AppButton(
          key: const Key('product_assign_barcode'),
          label: has ? 'Change barcode' : 'Assign barcode',
          icon: Icons.qr_code_scanner,
          variant: AppButtonVariant.secondary,
          onPressed: () => showAppBottomSheet<void>(
            context: context,
            title: has ? 'Change barcode' : 'Assign barcode',
            subtitle: product.name,
            builder: (_) => BlocProvider<ProductBarcodeCubit>.value(
              value: context.read<ProductBarcodeCubit>(),
              child: _Form(
                product: product,
                onSaved: () {
                  onChanged();
                  showAppMessage(
                    context,
                    'Barcode saved.',
                    type: AppMessageType.success,
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Form extends StatefulWidget {
  const _Form({required this.product, required this.onSaved});

  final Product product;
  final VoidCallback onSaved;

  @override
  State<_Form> createState() => _FormState();
}

class _FormState extends State<_Form> {
  late final TextEditingController _code = TextEditingController(
    text: widget.product.barcode ?? '',
  );
  bool _camera = false;
  String? _error;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final cubit = context.read<ProductBarcodeCubit>();
    final error = await cubit.assign(widget.product.id, _code.text);
    if (!mounted) {
      return;
    }
    if (error == null) {
      Navigator.of(context).pop();
      widget.onSaved();
      return;
    }
    setState(() => _error = error);
  }

  @override
  Widget build(BuildContext context) {
    final saving = context.watch<ProductBarcodeCubit>().state;
    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_camera)
            PosScannerPanel(
              height: 200,
              paused: false,
              onPausedChanged: (_) {},
              onManualCode: (code) => setState(() {
                _code.text = code;
                _camera = false;
              }),
              onCode: (raw, format) {
                final codes = ScanCodeResolver.resolve(raw, format: format);
                if (codes.codes.isNotEmpty) {
                  setState(() {
                    _code.text = codes.codes.first;
                    _camera = false;
                    _error = null;
                  });
                }
              },
            )
          else ...[
            AppTextField(
              key: const Key('product_barcode_field'),
              controller: _code,
              label: 'Barcode',
              errorText: _error,
              autofocus: true,
              onSubmitted: (_) => _save(),
            ),
            AppSpacing.gap8,
            if (defaultTargetPlatform != TargetPlatform.windows)
              AppButton(
                key: const Key('product_barcode_scan'),
                label: 'Scan with camera',
                icon: Icons.photo_camera_outlined,
                variant: AppButtonVariant.outlined,
                onPressed: () => setState(() => _camera = true),
              ),
            AppSpacing.gap12,
            AppButton(
              key: const Key('product_barcode_save'),
              label: 'Save barcode',
              expand: true,
              loading: saving,
              onPressed: _save,
            ),
          ],
          AppSpacing.gap8,
        ],
      ),
    );
  }
}

/// Opens the camera scanner in a sheet and returns the first code read, or
/// null when the sheet is dismissed. Permission and camera problems are shown
/// by the panel, which also accepts a typed code.
Future<String?> scanBarcode(BuildContext context) {
  var done = false;
  return showAppBottomSheet<String>(
    context: context,
    title: 'Scan barcode',
    builder: (sheet) {
      void finish(String code) {
        // The camera can report the same code again while the sheet closes.
        if (done) {
          return;
        }
        done = true;
        Navigator.of(sheet).pop(code);
      }

      return Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.of(sheet).viewInsets.bottom,
        ),
        child: PosScannerPanel(
          paused: false,
          onPausedChanged: (_) {},
          onManualCode: finish,
          onCode: (raw, format) {
            final codes = ScanCodeResolver.resolve(raw, format: format).codes;
            if (codes.isNotEmpty) {
              finish(codes.first);
            }
          },
        ),
      );
    },
  );
}
