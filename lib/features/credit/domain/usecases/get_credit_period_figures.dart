import 'package:inventrix/core/result/result.dart';
import 'package:inventrix/features/credit/domain/entities/credit_period_figures.dart';
import 'package:inventrix/features/credit/domain/repositories/credit_report_repository.dart';

/// Credit sales and collections of a period (definitions on
/// [CreditPeriodFigures]).
final class GetCreditPeriodFigures {
  /// Creates the use case.
  const GetCreditPeriodFigures(this._repository);

  final CreditReportRepository _repository;

  /// Figures from [from] (inclusive) to [to] (exclusive).
  Future<Result<CreditPeriodFigures>> call(DateTime from, DateTime to) =>
      _repository.periodFigures(from, to);
}
