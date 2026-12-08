import 'package:equatable/equatable.dart';
import 'package:inventrix/core/result/result.dart';
import 'package:inventrix/features/inventory/domain/repositories/inventory_repository.dart';
import 'package:inventrix/features/pos/domain/services/scan_code_resolver.dart';
import 'package:inventrix/features/products/domain/entities/product.dart';
import 'package:inventrix/features/products/domain/repositories/product_repository.dart';
import 'package:inventrix/shared/domain/value_objects/quantity.dart';

/// What a scan or a typed code led to.
sealed class ScanOutcome extends Equatable {
  const ScanOutcome();

  @override
  List<Object?> get props => const [];
}

/// A sellable product with stock.
final class ScanFound extends ScanOutcome {
  /// Creates the outcome.
  const ScanFound(this.product, this.available);

  /// The product.
  final Product product;

  /// Stock on hand right now.
  final Quantity available;

  @override
  List<Object?> get props => [product, available];
}

/// No product has this barcode or SKU.
final class ScanNotFound extends ScanOutcome {
  /// Creates the outcome.
  const ScanNotFound(this.code);

  /// The code as read (trimmed).
  final String code;

  @override
  List<Object?> get props => [code];
}

/// The scan is not a product code at all (for example a QR code holding a
/// web address) or cannot be read.
final class ScanNotAProductCode extends ScanOutcome {
  /// Creates the outcome.
  const ScanNotAProductCode(this.problem);

  /// Why.
  final ScanProblem problem;

  @override
  List<Object?> get props => [problem];
}

/// The product exists but is archived, so it cannot be sold.
final class ScanProductArchived extends ScanOutcome {
  /// Creates the outcome.
  const ScanProductArchived(this.product);

  /// The product.
  final Product product;

  @override
  List<Object?> get props => [product];
}

/// The product exists but nothing is in stock.
final class ScanOutOfStock extends ScanOutcome {
  /// Creates the outcome.
  const ScanOutOfStock(this.product);

  /// The product.
  final Product product;

  @override
  List<Object?> get props => [product];
}

/// Finds the product behind a scanned or typed code, using the existing
/// product barcode and SKU fields (nothing is stored for scanning).
///
/// The result only says what the code means; adding to the cart, the stock
/// check for the quantity wanted and the price are the cart's job, and
/// posting re-checks everything inside its own transaction.
final class LookupScannedProduct {
  /// Creates the use case.
  const LookupScannedProduct({
    required ProductRepository products,
    required InventoryRepository inventory,
  }) : _products = products,
       _inventory = inventory;

  final ProductRepository _products;
  final InventoryRepository _inventory;

  /// Looks [raw] up, read as [format].
  Future<Result<ScanOutcome>> call(
    String raw, {
    ScanFormat format = ScanFormat.manual,
  }) async {
    final candidates = ScanCodeResolver.resolve(raw, format: format);
    final problem = candidates.problem;
    if (problem != null) {
      return Result.success(ScanNotAProductCode(problem));
    }
    final found = await _products.findByCode(candidates.codes);
    if (found.isFailure) {
      return Result.failure(found.failureOrNull!);
    }
    final product = found.valueOrNull;
    if (product == null) {
      return Result.success(ScanNotFound(candidates.raw));
    }
    if (product.isArchived) {
      return Result.success(ScanProductArchived(product));
    }
    final balance = await _inventory.getBalance(product.id);
    final stock = balance.valueOrNull;
    if (stock == null) {
      return Result.failure(balance.failureOrNull!);
    }
    if (!stock.quantityOnHand.isPositive) {
      return Result.success(ScanOutOfStock(product));
    }
    return Result.success(ScanFound(product, stock.quantityOnHand));
  }
}
