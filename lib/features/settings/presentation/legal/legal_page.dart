import 'package:inventrix/features/settings/presentation/legal/legal_content.dart';
import 'package:material_ui/material_ui.dart';

/// Shows a legal document.
class LegalPage extends StatelessWidget {
  /// Creates the page.
  const LegalPage({required this.title, required this.sections, super.key});

  /// Name of the document.
  final String title;

  /// Its parts, in order.
  final List<LegalSection> sections;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: SelectionArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('Last updated: $legalUpdated', style: text.bodySmall),
                  for (final (heading, body) in sections) ...[
                    const SizedBox(height: 24),
                    Text(heading, style: text.titleMedium),
                    const SizedBox(height: 8),
                    Text(body, style: text.bodyMedium),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
