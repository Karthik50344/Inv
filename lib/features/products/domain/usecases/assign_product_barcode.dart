import 'package:inventrix/core/errors/failure.dart';
import 'package:inventrix/core/result/result.dart';
import 'package:inventrix/core/services/clock.dart';
import 'package:inventrix/core/services/id_generator.dart';
import 'package:inventrix/core/services/transaction_runner.dart';
import 'package:inventrix/features/products/domain/entities/product.dart';
import 'package:inventrix/features/products/domain/repositories/product_repository.dart';
import 'package:inventrix/features/products/domain/services/barcode_rules.dart';
import 'package:inventrix/features/products/domain/services/product_audit.dart';
import 'package:inventrix/shared/domain/audit/audit_log_repository.dart';

/// Gives a product a barcode (or replaces its barcode) without touching any
/// other field.
///
/// This is the product-management action behind the POS "unknown barcode"
/// flow: a code that no product has can be attached to the right product in
/// two taps. The barcode follows the same format rule as the product form
/// (`BarcodeRules`) and must be unused: it is never silently shared between
/// two products, and the database's unique index backs the check up.
///
/// Archived products may be given a barcode too (it is master data); they
/// still cannot be sold until restored.
final class AssignProductBarcode {
  /// Creates the use case.
  const AssignProductBarcode({
    required ProductRepository products,
    required AuditLogRepository audit,
    required TransactionRunner transactions,
    required IdGenerator ids,
    required Clock clock,
  }) : _products = products,
       _audit = audit,
       _transactions = transactions,
       _ids = ids,
       _clock = clock;

  final ProductRepository _products;
  final AuditLogRepository _audit;
  final TransactionRunner _transactions;
  final IdGenerator _ids;
  final Clock _clock;

  /// Sets [barcode] on product [productId] and returns the updated product.
  ///
  /// Field errors use the key `barcode`.
  Future<Result<Product>> call(String productId, String barcode) async {
    final normalized = BarcodeRules.normalize(barcode);
    final problem = BarcodeRules.problem(barcode);
    if (normalized == null || problem != null) {
      return Result.failure(_invalid(problem ?? 'Enter or scan a barcode.'));
    }
    return _transactions.runResult(() async {
      final existing = (await _products.getById(productId)).getOrThrow();
      if (existing.barcode == normalized) {
        return existing;
      }
      final taken = (await _products.barcodeExists(
        normalized,
        excludeId: productId,
      )).getOrThrow();
      if (taken) {
        throw FailureException(
          _invalid('This barcode is already used by another product.'),
        );
      }
      final updated = existing.withBarcode(normalized, at: _clock.now());
      (await _products.update(updated)).getOrThrow();
      final entry = ProductAudit.updated(existing, updated, id: _ids.newId());
      if (entry != null) {
        (await _audit.record(entry)).getOrThrow();
      }
      return updated;
    });
  }

  ValidationFailure _invalid(String message) =>
      ValidationFailure(message, fieldErrors: {'barcode': message});
}
