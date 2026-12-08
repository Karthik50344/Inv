import 'package:drift/drift.dart';
import 'package:inventrix/core/database/app_database.dart';
import 'package:inventrix/core/database/database_failure_mapper.dart';
import 'package:inventrix/core/result/result.dart';
import 'package:inventrix/core/utils/epoch.dart';
import 'package:inventrix/features/pos/domain/entities/pos_saved_receipt.dart';
import 'package:inventrix/features/pos/domain/repositories/pos_receipt_repository.dart';

/// Stores receipt details and the unpaid cart in `app_settings` (keys
/// `pos_rcpt_<invoiceId>`, `pos_rcpt_index`, `pos_cart_draft`): no new table,
/// so no migration, and backups carry them.
final class DriftPosReceiptRepository implements PosReceiptRepository {
  /// Creates the repository.
  const DriftPosReceiptRepository(this._db);

  final AppDatabase _db;

  static const String _prefix = 'pos_rcpt_';
  static const String _index = 'pos_rcpt_index';
  static const String _cart = 'pos_cart_draft';

  Future<String?> _get(String key) async {
    final row = await (_db.select(
      _db.appSettings,
    )..where((t) => t.key.equals(key))).getSingleOrNull();
    return row?.value;
  }

  Future<void> _put(String key, String value) => _db
      .into(_db.appSettings)
      .insertOnConflictUpdate(
        AppSettingsCompanion(
          key: Value(key),
          value: Value(value),
          updatedAt: Value(toEpochMs(DateTime.now())),
        ),
      );

  Future<void> _delete(String key) =>
      (_db.delete(_db.appSettings)..where((t) => t.key.equals(key))).go();

  Future<List<String>> _ids() async {
    final text = await _get(_index);
    return text == null || text.isEmpty ? <String>[] : text.split(',');
  }

  @override
  Future<Result<void>> save(PosReceiptExtras extras, {int keep = 50}) =>
      guardDatabase<void>(
        () => _db.transaction(() async {
          await _put('$_prefix${extras.invoiceId}', extras.encode());
          final ids = [
            extras.invoiceId,
            for (final id in await _ids())
              if (id != extras.invoiceId) id,
          ];
          for (final old in ids.skip(keep)) {
            await _delete('$_prefix$old');
          }
          await _put(_index, ids.take(keep).join(','));
        }),
      );

  @override
  Future<Result<PosReceiptExtras?>> find(String invoiceId) =>
      guardDatabase<PosReceiptExtras?>(() async {
        final text = await _get('$_prefix$invoiceId');
        return text == null ? null : PosReceiptExtras.decode(text);
      });

  @override
  Future<Result<List<PosReceiptExtras>>> recent({int limit = 30}) =>
      guardDatabase<List<PosReceiptExtras>>(() async {
        final out = <PosReceiptExtras>[];
        for (final id in (await _ids()).take(limit)) {
          final text = await _get('$_prefix$id');
          final record = text == null ? null : PosReceiptExtras.decode(text);
          if (record != null) {
            out.add(record);
          }
        }
        return out;
      });

  @override
  Future<Result<PosCartDraft?>> loadCart() => guardDatabase<PosCartDraft?>(
    () async => PosCartDraft.decode(await _get(_cart)),
  );

  @override
  Future<Result<void>> saveCart(PosCartDraft draft) =>
      guardDatabase<void>(() async {
        if (draft.lines.isEmpty) {
          await _delete(_cart);
        } else {
          await _put(_cart, draft.encode());
        }
      });
}
