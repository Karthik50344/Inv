/// The look of a printed (PDF) sales invoice.
///
/// Only the layout changes: every template prints the same stored invoice
/// and tax snapshots. The [name] is what gets persisted, so do not rename
/// members.
enum InvoiceTemplate {
  /// The original layout (the default).
  standard(
    label: 'Standard',
    description: 'Simple layout with a boxed customer section.',
  ),

  /// Bordered, black and white layout like a traditional Indian GST invoice.
  classicTax(
    label: 'Classic tax invoice',
    description: 'Bordered layout with tax breakup, as in Tally-style bills.',
  ),

  /// Coloured header, tax breakup table and a summary card.
  modernBlue(
    label: 'Modern blue',
    description: 'Blue header, bank details and a payment summary card.',
  );

  const InvoiceTemplate({required this.label, required this.description});

  /// Name shown in the settings screen.
  final String label;

  /// One line explaining the look.
  final String description;

  /// The template called [name] (as persisted), or [fallback] when the
  /// stored text is missing or unknown.
  static InvoiceTemplate parse(
    String? name, {
    InvoiceTemplate fallback = standard,
  }) {
    for (final template in values) {
      if (template.name == name) {
        return template;
      }
    }
    return fallback;
  }
}
