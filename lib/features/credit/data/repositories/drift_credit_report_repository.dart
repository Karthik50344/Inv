import 'package:drift/drift.dart';
import 'package:inventrix/core/database/app_database.dart';
import 'package:inventrix/core/errors/failure.dart';
import 'package:inventrix/core/result/result.dart';
import 'package:inventrix/features/credit/domain/entities/credit_period_figures.dart';
import 'package:inventrix/features/credit/domain/repositories/credit_report_repository.dart';
import 'package:inventrix/features/settings/domain/repositories/settings_repository.dart';

/// Credit sales and collections from the posted documents (nothing stored).
final class DriftCreditReportRepository implements CreditReportRepository {
  /// Creates the repository.
  const DriftCreditReportRepository(this._db, this._settings);

  final AppDatabase _db;
  final SettingsRepository _settings;

  @override
  Future<Result<CreditPeriodFigures>> periodFigures(
    DateTime from,
    DateTime to,
  ) async {
    final currencyResult = await _settings.getCurrencyConfig();
    final currency = currencyResult.valueOrNull;
    if (currency == null) {
      return Result.failure(currencyResult.failureOrNull!);
    }
    final start = DateTime.utc(from.year, from.month, from.day);
    final end = DateTime.utc(to.year, to.month, to.day);
    try {
      final sales = await _db.customSelect(
        'SELECT COUNT(*) AS n, '
        'COALESCE(SUM(i.total_minor), 0) AS total_minor, '
        'COALESCE(SUM(MAX(0, i.total_minor - COALESCE(a.paid, 0))), 0) '
        'AS credit_minor '
        'FROM sales_invoices i '
        'LEFT JOIN ('
        '  SELECT al.sales_invoice_id AS id, SUM(al.amount_minor) AS paid '
        '  FROM payment_allocations al '
        '  JOIN payments p ON p.id = al.payment_id '
        "  WHERE p.kind = 'payment' AND ("
        "    p.idempotency_key LIKE 'sale-' || al.sales_invoice_id || '-pay-%' "
        "    OR p.idempotency_key = 'walk-in-sale-' || al.sales_invoice_id) "
        '  GROUP BY al.sales_invoice_id'
        ') a ON a.id = i.id '
        "WHERE i.status = 'posted' AND i.invoice_date >= ? "
        'AND i.invoice_date < ?',
        variables: [
          Variable.withInt(start.millisecondsSinceEpoch),
          Variable.withInt(end.millisecondsSinceEpoch),
        ],
      ).getSingle();
      final money = await _db.customSelect(
        'SELECT COALESCE(SUM(CASE kind WHEN \'payment\' THEN amount_minor '
        'ELSE -amount_minor END), 0) AS net_minor '
        'FROM payments '
        "WHERE party_type = 'customer' AND payment_date >= ? "
        'AND payment_date < ?',
        variables: [
          Variable.withInt(start.millisecondsSinceEpoch),
          Variable.withInt(end.millisecondsSinceEpoch),
        ],
      ).getSingle();
      return Result.success(
        CreditPeriodFigures(
          invoiceCount: sales.read<int>('n'),
          salesTotal: currency.fromMinor(sales.read<int>('total_minor')),
          creditSales: currency.fromMinor(sales.read<int>('credit_minor')),
          collections: currency.fromMinor(money.read<int>('net_minor')),
        ),
      );
    } on Object catch (error, stack) {
      return Result.failure(
        DatabaseFailure(
          'The credit figures could not be read.',
          cause: error,
          stackTrace: stack,
        ),
      );
    }
  }
}
