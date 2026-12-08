import 'package:inventrix/features/pos/domain/receipt/receipt_document.dart';
import 'package:material_ui/material_ui.dart';

/// The receipt as it will print: monospaced lines at the paper's column
/// count, scaled to fit the screen.
class ReceiptPreview extends StatelessWidget {
  /// Creates the preview.
  const ReceiptPreview({required this.document, super.key});

  /// The laid-out receipt.
  final ReceiptDocument document;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    const size = 13.0;
    final base = TextStyle(
      fontFamily: 'monospace',
      fontFamilyFallback: const ['Courier New', 'Courier'],
      fontSize: size,
      height: 1.25,
      color: Colors.black87,
    );
    return DecoratedBox(
      key: const Key('pos_receipt_preview'),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.topCenter,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final line in document.lines)
                Text(
                  line.text.isEmpty ? ' ' : line.text,
                  softWrap: false,
                  style: base.copyWith(
                    fontWeight: line.bold ? FontWeight.w700 : FontWeight.w400,
                    fontSize: line.large ? size * 2 : size,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
