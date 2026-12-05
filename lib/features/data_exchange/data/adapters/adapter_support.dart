import 'package:inventrix/core/errors/failure.dart';
import 'package:inventrix/features/data_exchange/domain/entities/import_models.dart';

/// Turns a failure of an existing validator into row issues. [fieldMap]
/// renames the validator's field names (`taxId`) to file keys (`tax_id`).
List<RowIssue> issuesFromFailure(
  Failure failure,
  Map<String, String> fieldMap,
) {
  if (failure is ValidationFailure && failure.fieldErrors.isNotEmpty) {
    return [
      for (final e in failure.fieldErrors.entries)
        RowIssue(
          row: 0,
          field: fieldMap[e.key] ?? e.key,
          code: 'invalid_value',
          message: e.value,
        ),
    ];
  }
  return [RowIssue(row: 0, code: 'invalid_row', message: failure.message)];
}

/// Same-text comparison key: lower case, one space between words.
String keyOf(String text) =>
    text.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

/// The status text of a file ("active", "archived", "inactive") as
/// `active` / `archived`; empty text gives [fallback]; anything else `null`.
String? canonicalStatus(String raw, {required String fallback}) {
  switch (raw.trim().toLowerCase()) {
    case '':
      return fallback;
    case 'active':
      return 'active';
    case 'archived':
    case 'inactive':
      return 'archived';
  }
  return null;
}

/// The issue for a status text that is not active / archived.
const RowIssue invalidStatusIssue = RowIssue(
  row: 0,
  field: 'status',
  code: 'invalid_value',
  message: 'Status must be active or archived.',
);

/// Parses yes / no values; `null` when the text is neither.
bool? parseYesNo(String text) {
  switch (text.trim().toLowerCase()) {
    case 'yes':
    case 'y':
    case 'true':
    case '1':
      return true;
    case 'no':
    case 'n':
    case 'false':
    case '0':
      return false;
  }
  return null;
}
