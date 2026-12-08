import 'package:inventrix/app/theme/app_spacing.dart';
import 'package:inventrix/features/products/domain/entities/product.dart';
import 'package:inventrix/shared/presentation/widgets/app_widgets.dart';
import 'package:material_ui/material_ui.dart';

/// "This barcode is not in your products": pick the product it belongs to.
///
/// Only the barcode of the chosen product changes. The assign step refuses
/// a barcode that another product already has.
Future<void> showAssignBarcodeSheet(
  BuildContext context, {
  required String code,
  required Future<List<Product>> Function(String query) search,
  required Future<String?> Function(String productId) assign,
}) => showAppBottomSheet<void>(
  context: context,
  title: 'Assign barcode',
  subtitle: code,
  builder: (_) => _AssignForm(search: search, assign: assign),
);

class _AssignForm extends StatefulWidget {
  const _AssignForm({required this.search, required this.assign});

  final Future<List<Product>> Function(String query) search;
  final Future<String?> Function(String productId) assign;

  @override
  State<_AssignForm> createState() => _AssignFormState();
}

class _AssignFormState extends State<_AssignForm> {
  List<Product> _results = const [];
  String? _error;
  bool _busy = false;
  int _token = 0;

  Future<void> _search(String query) async {
    final token = ++_token;
    final found = await widget.search(query);
    if (mounted && token == _token) {
      setState(() => _results = found);
    }
  }

  Future<void> _pick(Product product) async {
    if (_busy) {
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final error = await widget.assign(product.id);
    if (!mounted) {
      return;
    }
    if (error == null) {
      Navigator.of(context).pop();
      return;
    }
    setState(() {
      _busy = false;
      _error = error;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Search the product this barcode belongs to. It will be saved on '
            'the product and added to the bill.',
            style: theme.textTheme.bodyMedium,
          ),
          AppSpacing.gap12,
          AppSearchField(
            key: const Key('pos_assign_search'),
            hintText: 'Product name or SKU',
            autofocus: true,
            padding: EdgeInsets.zero,
            onChanged: _search,
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.s8),
              child: Text(
                _error!,
                style: TextStyle(color: theme.colorScheme.error),
              ),
            ),
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 320),
            child: ListView(
              shrinkWrap: true,
              children: [
                for (final p in _results)
                  ListTile(
                    key: Key('pos_assign_${p.id}'),
                    title: Text(p.name),
                    subtitle: Text(
                      p.barcode == null
                          ? p.sku
                          : '${p.sku} · already has barcode ${p.barcode}',
                    ),
                    enabled: !_busy,
                    onTap: () => _pick(p),
                  ),
              ],
            ),
          ),
          AppSpacing.gap8,
        ],
      ),
    );
  }
}
