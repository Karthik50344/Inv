import 'package:inventrix/core/errors/failure.dart';
import 'package:inventrix/core/result/result.dart';
import 'package:inventrix/core/services/clock.dart';
import 'package:inventrix/core/services/id_generator.dart';
import 'package:inventrix/core/services/transaction_runner.dart';
import 'package:inventrix/features/credit/domain/entities/credit_override.dart';
import 'package:inventrix/features/credit/domain/services/credit_enforcer.dart';
import 'package:inventrix/features/payments/domain/entities/party_type.dart';
import 'package:inventrix/features/inventory/domain/entities/stock_movement.dart';
import 'package:inventrix/features/inventory/domain/entities/stock_movement_type.dart';
import 'package:inventrix/features/inventory/domain/repositories/inventory_repository.dart';
import 'package:inventrix/features/inventory/domain/services/stock_calculator.dart';
import 'package:inventrix/features/products/domain/repositories/product_repository.dart';
import 'package:inventrix/features/purchases/domain/entities/purchase_invoice.dart';
import 'package:inventrix/features/purchases/domain/repositories/purchase_repository.dart';
import 'package:inventrix/features/purchases/domain/services/purchase_integrity.dart';
import 'package:inventrix/features/settings/domain/repositories/settings_repository.dart';
import 'package:inventrix/features/suppliers/domain/repositories/supplier_repository.dart';
import 'package:inventrix/shared/domain/audit/audit_entry.dart';
import 'package:inventrix/shared/domain/audit/audit_log_repository.dart';
import 'package:inventrix/shared/domain/enums/document_status.dart';
import 'package:inventrix/shared/domain/services/document_kind.dart';
import 'package:inventrix/shared/domain/services/document_sequence_repository.dart';
import 'package:inventrix/shared/domain/value_objects/money.dart';

/// Posts a purchase: assigns its number, marks it posted and adds every line
/// to stock at its net cost (weighted average cost), all in one transaction.
///
/// Everything is re-validated inside the transaction: UI state is advisory.
/// A second post of the same invoice fails (its status is no longer
/// postable, and the ledger's unique source index would reject duplicate
/// movements), so stock can never be received twice.
///
/// **Payable limit.** The unpaid part of the purchase (total minus what is
/// paid at posting) is added to what we already owe the supplier and checked
/// against the supplier's limit by [CreditEnforcer] in the same transaction.
/// Over the limit the posting fails with `CreditLimitExceededFailure` unless
/// an override with a reason is given.
final class PostPurchase {
  /// Creates the use case.
  const PostPurchase({
    required PurchaseRepository purchases,
    required SupplierRepository suppliers,
    required ProductRepository products,
    required InventoryRepository inventory,
    required DocumentSequenceRepository sequences,
    required SettingsRepository settings,
    required AuditLogRepository audit,
    required TransactionRunner transactions,
    required IdGenerator ids,
    required Clock clock,
    required CreditEnforcer? credit,
  }) : _purchases = purchases,
       _suppliers = suppliers,
       _products = products,
       _inventory = inventory,
       _sequences = sequences,
       _settings = settings,
       _audit = audit,
       _transactions = transactions,
       _ids = ids,
       _clock = clock,
       _credit = credit;

  final PurchaseRepository _purchases;
  final SupplierRepository _suppliers;
  final ProductRepository _products;
  final InventoryRepository _inventory;
  final DocumentSequenceRepository _sequences;
  final SettingsRepository _settings;
  final AuditLogRepository _audit;
  final TransactionRunner _transactions;
  final IdGenerator _ids;
  final Clock _clock;
  final CreditEnforcer? _credit;

  /// Posts purchase [id] and returns the posted invoice.
  ///
  /// [paidAtPosting] is the money recorded together with the posting by the
  /// caller (`PostPurchaseWithPayments`) in the same transaction; it
  /// defaults to zero, so a plain call treats the whole total as new payable.
  /// [override] approves going over the supplier's limit.
  Future<Result<PurchaseInvoice>> call(
    String id, {
    Money? paidAtPosting,
    CreditOverrideRequest? override,
  }) => _transactions.runResult(() async {
    // 1. Validate the document and its status.
    final invoice = (await _purchases.getById(id)).getOrThrow();
    final approvalRequired = (await _settings.isPurchaseApprovalRequired())
        .getOrThrow();
    _requirePostable(invoice, approvalRequired: approvalRequired);
    final problem = PurchaseIntegrity.findProblem(invoice);
    if (problem != null) {
      throw FailureException(ValidationFailure(problem));
    }

    // 2. Validate the supplier and every product.
    final supplier = (await _suppliers.getById(invoice.supplierId))
        .getOrThrow();
    if (supplier.isArchived) {
      throw FailureException(
        ValidationFailure(
          '${supplier.name} is archived. Restore the supplier first.',
        ),
      );
    }
    for (final line in invoice.lines) {
      final product = (await _products.getById(line.productId)).getOrThrow();
      if (product.isArchived) {
        throw FailureException(
          ValidationFailure(
            '${product.name} is archived. Restore it or remove the line.',
          ),
        );
      }
    }

    // 3. Payable limit on the unpaid part, before the purchase counts in
    //    what we owe the supplier.
    final credit = _credit;
    if (credit != null) {
      final total = invoice.totals.total;
      final paid = paidAtPosting ?? (total - total);
      if (paid.currencyCode != total.currencyCode ||
          paid.decimalPlaces != total.decimalPlaces ||
          paid.isNegative ||
          paid > total) {
        throw const FailureException(
          ValidationFailure('The amount paid must be between zero and the total.'),
        );
      }
      await credit.enforce(
        type: PartyType.supplier,
        partyId: invoice.supplierId,
        documentType: PurchaseNumbering.sourceType,
        documentId: id,
        unpaid: total - paid,
        at: _clock.now(),
        override: override,
      );
    }

    // 4. Number, status, stock, audit: all inside this transaction.
    final now = _clock.now();
    final number = (await _sequences.nextNumber(DocumentKind.purchaseInvoice))
        .getOrThrow();
    (await _purchases.markPosted(id, number: number, at: now)).getOrThrow();

    for (final line in invoice.lines) {
      // Re-read per line: several lines may share a product.
      final balance = (await _inventory.getBalance(line.productId))
          .getOrThrow();
      final posting = StockCalculator.stockIn(
        balance.position,
        line.quantity,
        line.net,
      );
      final movement = StockMovement(
        id: _ids.newId(),
        productId: line.productId,
        type: StockMovementType.purchase,
        quantityDelta: posting.quantityDelta,
        totalCost: posting.costDelta,
        unitCost: posting.costDelta.perUnit(line.quantity),
        sourceType: PurchaseNumbering.sourceType,
        sourceId: id,
        sourceLineId: line.id,
        occurredAt: now,
        createdAt: now,
      );
      (await _inventory.applyMovement(movement, posting.position)).getOrThrow();
    }

    (await _audit.record(
      AuditEntry(
        id: _ids.newId(),
        entityType: PurchaseNumbering.sourceType,
        entityId: id,
        action: 'posted',
        summary:
            'Posted $number from ${invoice.supplierName}: '
            '${invoice.lines.length} line(s), total ${invoice.totals.total}',
        occurredAt: now,
      ),
    )).getOrThrow();
    return (await _purchases.getById(id)).getOrThrow();
  });

  void _requirePostable(
    PurchaseInvoice invoice, {
    required bool approvalRequired,
  }) {
    if (invoice.status == DocumentStatus.posted) {
      throw const FailureException(
        ValidationFailure('This purchase is already posted.'),
      );
    }
    if (!invoice.status.canTransitionTo(DocumentStatus.posted)) {
      throw FailureException(
        ValidationFailure(
          'A ${invoice.status.label.toLowerCase()} purchase cannot be posted.',
        ),
      );
    }
    final needsApproval =
        approvalRequired &&
        invoice.status != DocumentStatus.approved &&
        invoice.status != DocumentStatus.authorized;
    if (needsApproval) {
      throw const FailureException(
        ValidationFailure(
          'Purchases must be approved before they can be posted.',
        ),
      );
    }
  }
}
