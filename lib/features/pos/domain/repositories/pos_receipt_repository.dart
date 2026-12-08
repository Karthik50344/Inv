import 'package:inventrix/core/result/result.dart';
import 'package:inventrix/features/pos/domain/entities/pos_saved_receipt.dart';

/// Keeps the counter details of recent POS sales (for reprinting) and the
/// unpaid cart (so it survives a restart). Both are conveniences: a failure
/// here must never affect a sale.
abstract interface class PosReceiptRepository {
  /// Remembers [extras]; only the newest [keep] records are kept.
  Future<Result<void>> save(PosReceiptExtras extras, {int keep = 50});

  /// The record of invoice [invoiceId], or `null`.
  Future<Result<PosReceiptExtras?>> find(String invoiceId);

  /// The newest records first.
  Future<Result<List<PosReceiptExtras>>> recent({int limit = 30});

  /// The saved unpaid cart, or `null`.
  Future<Result<PosCartDraft?>> loadCart();

  /// Saves the unpaid cart; an empty draft removes it.
  Future<Result<void>> saveCart(PosCartDraft draft);
}
