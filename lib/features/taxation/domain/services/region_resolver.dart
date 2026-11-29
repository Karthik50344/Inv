import 'package:inventrix/features/taxation/domain/entities/india_states.dart';
import 'package:inventrix/features/taxation/domain/entities/tax_config.dart';

/// Turns a state typed as a name or as a code ("Karnataka", "karnataka ",
/// "KA") into one region code, so the business and its customers and
/// suppliers are compared on the same footing. Without this, "Karnataka"
/// and "KA" would look like two different states.
///
/// Order:
/// 1. a jurisdiction of the country whose region code or region name matches
///    (so the tax set-up decides for any country);
/// 2. for India, the list of states and union territories;
/// 3. otherwise the text itself, trimmed and upper-cased, so the same text
///    typed on both sides still compares equal.
abstract final class RegionResolver {
  /// The region code of [text] in [countryCode]; `null` for blank text.
  static String? codeOf(
    String? text, {
    required String countryCode,
    Iterable<TaxJurisdiction> jurisdictions = const [],
  }) {
    final cleaned = _clean(text);
    if (cleaned.isEmpty) {
      return null;
    }
    final key = cleaned.toLowerCase();
    for (final j in jurisdictions) {
      final code = j.regionCode;
      if (j.countryCode != countryCode || code == null) {
        continue;
      }
      if (code.toLowerCase() == key ||
          (j.regionName != null && _clean(j.regionName).toLowerCase() == key)) {
        return code.toUpperCase();
      }
    }
    if (countryCode == IndiaStates.countryCode) {
      final known = IndiaStates.find(cleaned);
      if (known != null) {
        return known.code;
      }
    }
    return cleaned.toUpperCase();
  }

  static String _clean(String? value) =>
      (value ?? '').trim().replaceAll(RegExp(r'\s+'), ' ');
}
