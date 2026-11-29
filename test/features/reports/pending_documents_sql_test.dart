import 'package:flutter_test/flutter_test.dart';
import 'package:inventrix/features/reports/data/repositories/report_queries.dart';
import 'package:inventrix/shared/domain/enums/document_status.dart';

void main() {
  test('pending query lists exactly the not-yet-posted statuses', () {
    const pending = [
      DocumentStatus.draft,
      DocumentStatus.created,
      DocumentStatus.pendingApproval,
      DocumentStatus.approved,
      DocumentStatus.authorized,
    ];
    for (final status in pending) {
      expect(pendingDocumentsSql, contains("'${status.dbName}'"));
    }
    for (final status in [
      DocumentStatus.posted,
      DocumentStatus.cancelled,
      DocumentStatus.voided,
    ]) {
      expect(pendingDocumentsSql, isNot(contains("'${status.dbName}'")));
    }
  });
}
