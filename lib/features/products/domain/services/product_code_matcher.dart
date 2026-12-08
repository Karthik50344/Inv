import 'package:inventrix/features/products/domain/entities/product.dart';

/// Decides which product a scanned or typed code refers to.
///
/// A barcode match always wins over a SKU match (a barcode is the code
/// printed on the pack, a SKU is the shop's own label). Within one kind the
/// order of [codes] decides, so callers list the most exact reading of the
/// scan first. Barcodes are compared exactly; SKUs are stored in upper case,
/// so they are compared case-insensitively.
abstract final class ProductCodeMatcher {
  /// The product of [products] that [codes] points to, or `null`.
  static Product? pick(Iterable<Product> products, List<String> codes) {
    final list = products.toList();
    for (final code in codes) {
      for (final product in list) {
        if (product.barcode != null && product.barcode == code) {
          return product;
        }
      }
    }
    for (final code in codes) {
      final upper = code.toUpperCase();
      for (final product in list) {
        if (product.sku == upper) {
          return product;
        }
      }
    }
    return null;
  }
}
