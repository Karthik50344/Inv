/// The one definition of what a product barcode may look like.
///
/// Shared by the product form (`ProductValidator`) and the POS "assign a
/// barcode" action, so a barcode that is accepted in one place is accepted
/// everywhere.
abstract final class BarcodeRules {
  /// 4-64 letters, numbers or dashes (covers EAN-13, EAN-8, UPC-A, UPC-E and
  /// typical Code 128 labels).
  static final RegExp pattern = RegExp(r'^[A-Za-z0-9\-]{4,64}$');

  /// Message shown when [pattern] does not match.
  static const String formatMessage =
      'Barcode must be 4-64 letters, numbers or dashes.';

  /// Removes surrounding spaces; `null` when nothing is left.
  static String? normalize(String raw) {
    final text = raw.trim();
    return text.isEmpty ? null : text;
  }

  /// Why [raw] cannot be a barcode, or `null` when it can.
  static String? problem(String raw) {
    final text = normalize(raw);
    if (text == null) {
      return 'Enter or scan a barcode.';
    }
    return pattern.hasMatch(text) ? null : formatMessage;
  }
}
