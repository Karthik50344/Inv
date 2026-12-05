import 'package:inventrix/core/result/result.dart';
import 'package:inventrix/features/data_exchange/domain/entities/data_record.dart';
import 'package:inventrix/features/data_exchange/domain/entities/dataset_spec.dart';
import 'package:inventrix/features/data_exchange/domain/entities/import_models.dart';
import 'package:inventrix/features/data_exchange/domain/entities/tabular_data.dart';
import 'package:inventrix/features/data_exchange/domain/services/dataset_adapter.dart';
import 'package:inventrix/features/data_exchange/domain/services/header_matcher.dart';

/// Turns a file into a dry-run [ImportPlan]: matches rows to existing
/// records, merges partial updates, validates every row with the dataset's
/// own validators and explains what would change. It never writes.
///
/// Rules that protect existing data:
/// * A **blank cell on an update keeps the existing value**; only the text
///   `[clear]` removes a value, and only for fields that may be empty.
/// * A column that is **not mapped is never touched**.
/// * Rows match by **id first**, then by the dataset's business key. An id
///   that belongs to no record is an error, an imported id never replaces
///   another record's id.
/// * Fields that are not importable (balances, stock, status) are ignored.
final class ImportPlanner {
  /// Creates the planner.
  const ImportPlanner();

  /// The text that clears a clearable field.
  static const String clearToken = '[clear]';

  /// Plans the import of [table] into [adapter]'s dataset.
  Future<Result<ImportPlan>> plan({
    required DatasetAdapter adapter,
    required TabularData table,
    required ColumnMapping mapping,
    required ImportMode mode,
  }) async {
    final spec = adapter.spec;
    final existingResult = await adapter.records();
    final existing = existingResult.valueOrNull;
    if (existing == null) {
      return Result.failure(existingResult.failureOrNull!);
    }
    final fileIssues = _checkMapping(spec, table, mapping, mode);
    final byId = {for (final r in existing) r.id: r};
    final keyOwners = <String, Set<String>>{};
    for (final r in existing) {
      for (final e in adapter.uniqueKeys(r.values).entries) {
        keyOwners.putIfAbsent('${e.key}=${e.value}', () => {}).add(r.id);
      }
    }
    final claimedKeys = <String, int>{};
    final seenIds = <String, int>{};
    final seenNew = <String, int>{};
    final rows = <PlannedRow>[];
    final missingRequired = [
      for (final f in spec.fields)
        if (f.required && f.importable && !f.technical && !mapping.has(f.key))
          f,
    ];

    for (var i = 0; i < table.rows.length; i++) {
      final source = table.rows[i];
      if (source.every((c) => c.trim().isEmpty)) {
        continue;
      }
      final rowNumber = i + 2;
      String? cell(String key) {
        final index = mapping.columns[key];
        if (index == null || index >= source.length) {
          return null;
        }
        return source[index].trim();
      }

      final issues = <RowIssue>[];
      RowIssue error(
        String code,
        String message, {
        String? field,
        String? suggestion,
      }) => RowIssue(
        row: rowNumber,
        field: field,
        code: code,
        message: message,
        suggestion: suggestion,
      );

      // 1. Find the existing record: id first, then the business key.
      DataRecord? matched;
      final idText = cell('id') ?? '';
      var matchFailed = false;
      if (idText.isNotEmpty) {
        matched = byId[idText];
        if (matched == null) {
          matchFailed = true;
          issues.add(
            error(
              'unknown_id',
              'The id "$idText" belongs to no record here.',
              field: 'id',
              suggestion:
                  'Clear the id to create a new record, or export again and '
                  'use the ids from that file.',
            ),
          );
        }
      } else {
        final probe = <String, String>{};
        for (final key in spec.matchKeyFields) {
          final v = cell(key);
          if (v != null && v.isNotEmpty && v != clearToken) {
            probe[key] = v;
          }
        }
        final owners = <String>{};
        for (final e in adapter.uniqueKeys(probe).entries) {
          owners.addAll(keyOwners['${e.key}=${e.value}'] ?? const {});
        }
        if (owners.length > 1) {
          matchFailed = true;
          issues.add(
            error(
              'ambiguous_match',
              'The row matches ${owners.length} different records.',
              suggestion: 'Put the id of the right record in the id column.',
            ),
          );
        } else if (owners.length == 1) {
          matched = byId[owners.first];
        }
      }

      // 2. Merge the imported values over the existing ones.
      final merged = <String, String>{
        for (final f in spec.fields)
          if (!f.technical) f.key: matched?.values[f.key] ?? '',
      };
      for (final f in spec.fields) {
        if (f.technical || !f.importable) {
          continue;
        }
        final v = cell(f.key);
        if (v == null) {
          continue; // column not mapped: untouched
        }
        if (v.toLowerCase() == clearToken) {
          if (!f.clearable) {
            issues.add(
              error(
                'not_clearable',
                '${f.label} cannot be cleared.',
                field: f.key,
              ),
            );
          } else {
            merged[f.key] = '';
          }
        } else if (v.isNotEmpty) {
          merged[f.key] = v;
        }
        // an empty cell: keep the existing value (or stay blank when new)
      }
      final currency = cell('currency');
      if (currency != null &&
          currency.isNotEmpty &&
          adapter.currencyCode != null &&
          currency.toUpperCase() != adapter.currencyCode) {
        issues.add(
          error(
            'currency_mismatch',
            'The file is in $currency but amounts are kept in '
                '${adapter.currencyCode}.',
            field: 'currency',
            suggestion: 'Convert the amounts, then import again.',
          ),
        );
      }

      // 3. What would this row do?
      var action = RowAction.invalid;
      if (!matchFailed) {
        if (matched == null) {
          action = mode == ImportMode.updateOnly
              ? RowAction.skip
              : RowAction.create;
          if (action == RowAction.skip) {
            issues.add(
              RowIssue(
                row: rowNumber,
                code: 'skipped_new',
                message: 'No existing record matches; update-only mode.',
                severity: IssueSeverity.warning,
              ),
            );
          }
        } else {
          action = mode == ImportMode.addOnly
              ? RowAction.skip
              : RowAction.update;
          if (action == RowAction.skip) {
            issues.add(
              RowIssue(
                row: rowNumber,
                code: 'skipped_existing',
                message: 'The record already exists; add-only mode.',
                severity: IssueSeverity.warning,
              ),
            );
          }
        }
      }

      var title = merged[spec.titleField] ?? '';
      if (title.isEmpty) {
        title = 'Row $rowNumber';
      }
      if (action == RowAction.skip || matchFailed) {
        rows.add(
          PlannedRow(
            rowNumber: rowNumber,
            title: title,
            action: matchFailed ? RowAction.invalid : action,
            issues: issues,
            matchedId: matched?.id,
          ),
        );
        continue;
      }

      // 4. Required, duplicates, validation.
      if (matched == null) {
        for (final f in missingRequired) {
          issues.add(
            error(
              'required_column_missing',
              '${f.label} is required for new records but the file has no '
                  'column for it.',
              field: f.key,
              suggestion: 'Map a column to ${f.label}.',
            ),
          );
        }
        for (final f in spec.fields) {
          if (f.required &&
              f.importable &&
              !f.technical &&
              mapping.has(f.key) &&
              (merged[f.key] ?? '').isEmpty) {
            issues.add(
              error('required', '${f.label} is required.', field: f.key),
            );
          }
        }
      }
      if (matched != null) {
        final firstRow = seenIds[matched.id];
        if (firstRow != null) {
          issues.add(
            error(
              'duplicate_row',
              'This record is already in row $firstRow of the file.',
              suggestion: 'Remove one of the rows.',
            ),
          );
        } else {
          seenIds[matched.id] = rowNumber;
        }
      }
      final check = await adapter.check(merged, matched);
      for (final i in check.issues) {
        issues.add(
          RowIssue(
            row: rowNumber,
            field: i.field,
            code: i.code,
            message: i.message,
            severity: i.severity,
            suggestion: i.suggestion,
          ),
        );
      }
      final canonical = check.canonical.isEmpty ? merged : check.canonical;
      for (final e in adapter.uniqueKeys(canonical).entries) {
        final key = '${e.key}=${e.value}';
        final owners = keyOwners[key] ?? const <String>{};
        if (owners.any((o) => o != matched?.id)) {
          issues.add(
            error(
              'duplicate_key',
              'Another record already uses ${spec.field(e.key)?.label ?? e.key} '
                  '"${canonical[e.key]}".',
              field: e.key,
            ),
          );
        }
        final claimedBy = claimedKeys[key];
        if (claimedBy != null) {
          issues.add(
            error(
              'duplicate_row',
              '${spec.field(e.key)?.label ?? e.key} "${canonical[e.key]}" '
                  'is also in row $claimedBy.',
              field: e.key,
              suggestion: 'Keep one of the rows.',
            ),
          );
        }
      }
      if (matched == null) {
        // Two identical new rows would create the same record twice.
        final fingerprint = [
          for (final f in spec.fields)
            if (!f.technical) (canonical[f.key] ?? '').toLowerCase(),
        ].join('\u0001');
        final firstRow = seenNew[fingerprint];
        if (firstRow != null) {
          issues.add(
            error(
              'duplicate_row',
              'Identical to row $firstRow of the file.',
              suggestion: 'Remove one of the rows.',
            ),
          );
        } else {
          seenNew[fingerprint] = rowNumber;
        }
      }
      if (matched == null && idText.isEmpty) {
        final dup = adapter.possibleDuplicate(canonical);
        if (dup != null) {
          issues.add(
            error(
              'ambiguous_match',
              'Looks like an existing record: $dup.',
              suggestion:
                  'Put its id in the id column to update it, or change the '
                  'phone / e-mail / tax id if it is really a new one.',
            ),
          );
        }
      }
      final hasError = issues.any((i) => i.severity == IssueSeverity.error);
      if (hasError) {
        rows.add(
          PlannedRow(
            rowNumber: rowNumber,
            title: canonical[spec.titleField]?.isNotEmpty == true
                ? canonical[spec.titleField]!
                : title,
            action: RowAction.invalid,
            issues: issues,
            matchedId: matched?.id,
          ),
        );
        continue;
      }
      for (final e in adapter.uniqueKeys(canonical).entries) {
        claimedKeys['${e.key}=${e.value}'] = rowNumber;
      }

      // 5. Before / after of an update.
      final changes = <FieldChange>[];
      if (matched != null) {
        for (final f in spec.fields) {
          if (f.technical || !f.importable || !mapping.has(f.key)) {
            continue;
          }
          final before = matched.values[f.key] ?? '';
          final after = canonical[f.key] ?? '';
          if (before != after) {
            changes.add(
              FieldChange(
                field: f.key,
                label: f.label,
                before: before,
                after: after,
              ),
            );
          }
        }
        if (changes.isEmpty) {
          action = RowAction.unchanged;
        }
      }
      rows.add(
        PlannedRow(
          rowNumber: rowNumber,
          title: canonical[spec.titleField]?.isNotEmpty == true
              ? canonical[spec.titleField]!
              : title,
          action: action,
          issues: issues,
          changes: changes,
          matchedId: matched?.id,
          matchedVersion: matched?.version,
          values: canonical,
        ),
      );
    }
    return Result.success(
      ImportPlan(
        datasetId: spec.id,
        mode: mode,
        rows: rows,
        fileIssues: fileIssues,
      ),
    );
  }

  List<RowIssue> _checkMapping(
    DatasetSpec spec,
    TabularData table,
    ColumnMapping mapping,
    ImportMode mode,
  ) {
    final issues = <RowIssue>[];
    for (final f in spec.fields) {
      final index = mapping.columns[f.key];
      if (index != null && !f.importable && !f.technical) {
        issues.add(
          RowIssue(
            row: 0,
            field: f.key,
            code: 'read_only_column',
            message: '${f.label} is for reference only and is never imported.',
            severity: IssueSeverity.warning,
          ),
        );
      }
    }
    final hasIdentifier =
        mapping.has('id') || spec.matchKeyFields.any(mapping.has);
    if (mode == ImportMode.updateOnly && !hasIdentifier) {
      issues.add(
        const RowIssue(
          row: 0,
          code: 'no_identifier',
          message:
              'Updating needs an id column or the business key column '
              '(for example SKU).',
          suggestion: 'Map the id column.',
        ),
      );
    }
    if (mode != ImportMode.updateOnly) {
      for (final f in spec.fields) {
        if (f.required && f.importable && !f.technical && !mapping.has(f.key)) {
          issues.add(
            RowIssue(
              row: 0,
              field: f.key,
              code: 'required_column_missing',
              message:
                  '${f.label} is required to create records and no column is '
                  'mapped to it. New records cannot be created.',
              suggestion: 'Map a column to ${f.label}.',
            ),
          );
        }
      }
    }
    if (table.headers.isEmpty) {
      issues.add(
        const RowIssue(
          row: 0,
          code: 'empty_file',
          message: 'The file has no header row.',
        ),
      );
    }
    return issues;
  }

  /// Convenience: the automatic mapping for [spec] and [table].
  ColumnMapping autoMap(DatasetSpec spec, TabularData table) =>
      HeaderMatcher.autoMap(spec, table.headers);
}
