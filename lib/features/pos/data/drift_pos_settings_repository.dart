import 'package:drift/drift.dart';
import 'package:inventrix/core/database/app_database.dart';
import 'package:inventrix/core/database/database_failure_mapper.dart';
import 'package:inventrix/core/result/result.dart';
import 'package:inventrix/core/utils/epoch.dart';
import 'package:inventrix/features/pos/domain/entities/pos_settings.dart';
import 'package:inventrix/features/pos/domain/repositories/pos_settings_repository.dart';

/// Stores [PosSettings] as rows of the existing `app_settings` table, so
/// there is no schema change and backups carry them along.
///
/// A value that is missing or unreadable falls back to its default, so a
/// restored backup from an older version never blocks the till.
final class DriftPosSettingsRepository implements PosSettingsRepository {
  /// Creates the repository.
  const DriftPosSettingsRepository(this._db);

  final AppDatabase _db;

  @override
  Future<Result<PosSettings>> load() => guardDatabase(_read);

  @override
  Future<Result<PosSettings>> update(
    PosSettings Function(PosSettings current) change,
  ) => guardDatabase(
    () => _db.transaction(() async {
      final current = await _read();
      final updated = _clean(change(current));
      if (updated == current) {
        return current;
      }
      final now = toEpochMs(DateTime.now());
      final entries = _toEntries(updated);
      for (final entry in entries.entries) {
        await _db
            .into(_db.appSettings)
            .insertOnConflictUpdate(
              AppSettingsCompanion(
                key: Value(entry.key),
                value: Value(entry.value),
                updatedAt: Value(now),
              ),
            );
      }
      return updated;
    }),
  );

  Future<PosSettings> _read() async {
    final rows = await (_db.select(
      _db.appSettings,
    )..where((t) => t.key.isIn(PosSettingKeys.all))).get();
    final v = {for (final row in rows) row.key: row.value};
    bool flag(String key, {required bool fallback}) {
      final value = v[key];
      return value == null ? fallback : value == 'true';
    }

    final cooldown = int.tryParse(v[PosSettingKeys.cooldownMs] ?? '');
    final port = int.tryParse(v[PosSettingKeys.printerPort] ?? '');
    return PosSettings(
      receiptWidth: ReceiptWidth.parse(v[PosSettingKeys.receiptWidth]),
      billingMode: BillingMode.parse(v[PosSettingKeys.billingMode]),
      receiptFooter:
          v[PosSettingKeys.receiptFooter] ?? PosSettings.defaultFooter,
      showBusinessAddress: flag(PosSettingKeys.showAddress, fallback: true),
      showBusinessPhone: flag(PosSettingKeys.showPhone, fallback: true),
      showTaxId: flag(PosSettingKeys.showTaxId, fallback: true),
      cashierName: v[PosSettingKeys.cashierName] ?? '',
      autoStartCamera: flag(PosSettingKeys.autoStartCamera, fallback: true),
      sameCodeCooldownMs:
          cooldown != null && PosSettings.cooldownChoices.contains(cooldown)
          ? cooldown
          : PosSettings.defaultCooldownMs,
      scanFeedback: flag(PosSettingKeys.scanFeedback, fallback: true),
      allowPriceEdit: flag(PosSettingKeys.allowPriceEdit, fallback: true),
      autoPrint: flag(PosSettingKeys.autoPrint, fallback: false),
      cutPaper: flag(PosSettingKeys.cutPaper, fallback: true),
      printer: PrinterConfig(
        kind: PrinterKind.parse(v[PosSettingKeys.printerKind]),
        address: v[PosSettingKeys.printerAddress] ?? '',
        port: port != null && port > 0 && port < 65536
            ? port
            : PrinterConfig.defaultPort,
        name: v[PosSettingKeys.printerName] ?? '',
      ),
    );
  }

  /// Trims and limits the free-text values before they are stored.
  PosSettings _clean(PosSettings s) {
    String limit(String text, int max) {
      final t = text.trim();
      return t.length > max ? t.substring(0, max) : t;
    }

    return s.copyWith(
      receiptFooter: limit(s.receiptFooter, PosSettings.maxFooterLength),
      cashierName: limit(s.cashierName, PosSettings.maxCashierLength),
      printer: s.printer.copyWith(
        address: s.printer.address.trim(),
        name: limit(s.printer.name, 60),
      ),
    );
  }

  Map<String, String> _toEntries(PosSettings s) => {
    PosSettingKeys.receiptWidth: s.receiptWidth.name,
    PosSettingKeys.billingMode: s.billingMode.name,
    PosSettingKeys.receiptFooter: s.receiptFooter,
    PosSettingKeys.showAddress: '${s.showBusinessAddress}',
    PosSettingKeys.showPhone: '${s.showBusinessPhone}',
    PosSettingKeys.showTaxId: '${s.showTaxId}',
    PosSettingKeys.cashierName: s.cashierName,
    PosSettingKeys.autoStartCamera: '${s.autoStartCamera}',
    PosSettingKeys.cooldownMs: '${s.sameCodeCooldownMs}',
    PosSettingKeys.scanFeedback: '${s.scanFeedback}',
    PosSettingKeys.allowPriceEdit: '${s.allowPriceEdit}',
    PosSettingKeys.autoPrint: '${s.autoPrint}',
    PosSettingKeys.cutPaper: '${s.cutPaper}',
    PosSettingKeys.printerKind: s.printer.kind.name,
    PosSettingKeys.printerAddress: s.printer.address,
    PosSettingKeys.printerPort: '${s.printer.port}',
    PosSettingKeys.printerName: s.printer.name,
  };
}
