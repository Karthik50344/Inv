import 'package:inventrix/features/taxation/domain/entities/tax_calculation.dart';

/// The business-level facts every tax calculation needs.
final class TaxContext {
  /// Creates a context.
  const TaxContext({
    required this.taxProfileId,
    required this.sellerLocation,
    this.isSellerTaxRegistered = true,
    this.sellerState,
  });

  /// The default, active tax profile.
  final String taxProfileId;

  /// Where the business is, as far as the tax settings know (country, and
  /// the region code kept by older versions of the tax preferences).
  final TaxLocation sellerLocation;

  /// The state of the business as typed in the business profile (a name or
  /// a code). It decides the business region; when blank, the region code
  /// of [sellerLocation] is used.
  final String? sellerState;

  /// Whether the business is registered for the tax (setting
  /// `tax_seller_registered`, default yes).
  final bool isSellerTaxRegistered;
}
