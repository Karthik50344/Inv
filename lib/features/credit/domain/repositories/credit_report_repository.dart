import 'package:inventrix/core/result/result.dart';
import 'package:inventrix/features/credit/domain/entities/credit_period_figures.dart';

/// Read-only credit figures for reports.
abstract interface class CreditReportRepository {
  /// Credit sales (see [CreditPeriodFigures]) and collections for invoices
  /// and payments dated from [from] (inclusive) to [to] (exclusive).
  Future<Result<CreditPeriodFigures>> periodFigures(DateTime from, DateTime to);
}
