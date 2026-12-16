import 'package:inventrix/features/data_exchange/interchange/domain/codec/value_codec.dart';
import 'package:inventrix/features/data_exchange/interchange/domain/package/dependency_resolver.dart';
import 'package:inventrix/features/data_exchange/interchange/domain/package/package_models.dart';
import 'package:inventrix/features/data_exchange/interchange/domain/package/package_reader.dart';
import 'package:inventrix/features/data_exchange/interchange/domain/package/row_rules.dart';
import 'package:inventrix/features/data_exchange/interchange/domain/ports/interchange_ports.dart';
import 'package:inventrix/features/data_exchange/interchange/domain/schema/column_def.dart';
import 'package:inventrix/features/data_exchange/interchange/domain/schema/interchange_modules.dart';

/// Rows of one sheet that decoded without errors.
final class ValidatedSheet {
  /// Creates the result.
  const ValidatedSheet({
    required this.sheet,
    required this.rows,
    required this.total,
    required this.invalid,
    required this.existingKeys,
  });

  /// The sheet.
  final SheetDef sheet;

  /// Decoded rows without errors, keyed by SQL column name.
  final List<ImportRow> rows;

  /// Non-empty rows in the file.
  final int total;

  /// Rows with at least one error.
  final int invalid;

  /// Primary keys of the database for this table.
  final Set<String> existingKeys;
}

/// The outcome of validating a file.
final class ValidationResult {
  /// Creates the result.
  const ValidationResult({
    required this.fileName,
    required this.module,
    required this.schemaVersion,
    required this.sheets,
    required this.issues,
  });

  /// The file.
  final String fileName;

  /// The detected module, `null` when detection failed.
  final ModuleDef? module;

  /// Schema version of the file (0 when unknown).
  final int schemaVersion;

  /// Per sheet, in import order. Empty when the structure is invalid.
  final List<ValidatedSheet> sheets;

  /// All findings.
  final List<ImportIssue> issues;

  /// Whether any finding blocks the import.
  bool get hasErrors => issues.any((i) => i.isError);

  /// The preview for [mode].
  ImportPreview preview(ImportMode mode) {
    final m = module;
    return ImportPreview(
      fileName: fileName,
      moduleId: m?.id ?? '',
      moduleLabel: m?.label ?? 'Unknown',
      schemaVersion: schemaVersion,
      importOrder: [for (final s in sheets) s.sheet.sheet],
      issues: issues,
      sheets: [
        for (final s in sheets)
          () {
            final valid = s.rows.length;
            final pk = s.sheet.def.primaryKey;
            final existing = s.rows
                .where((r) => s.existingKeys.contains(_key(r, pk)))
                .length;
            final isMaster = m?.kind == ModuleKind.master;
            return SheetPreview(
              sheet: s.sheet.sheet,
              table: s.sheet.table,
              total: s.total,
              valid: valid,
              invalid: s.invalid,
              existing: existing,
              toInsert: valid - existing,
              toUpdate: mode == ImportMode.upsert && isMaster ? existing : 0,
            );
          }(),
      ],
    );
  }
}

String _key(Map<String, Object?> row, List<String> pk) =>
    pk.map((c) => '${row[c]}').join('\u0001');

class _ExtraUnique {
  const _ExtraUnique(
    this.table,
    this.columns, {
    this.lowerCase = false,
    this.onlyWhereNull,
    required this.label,
  });

  final String table;
  final List<String> columns;
  final bool lowerCase;
  final String? onlyWhereNull;
  final String label;
}

/// Unique indexes that Drift's table DSL cannot express (partial / expression
/// indexes in `schema_extras.dart`).
const List<_ExtraUnique> _extraUniques = [
  _ExtraUnique('products', ['barcode'], label: 'barcode'),
  _ExtraUnique(
    'categories',
    ['name'],
    lowerCase: true,
    onlyWhereNull: 'archived_at',
    label: 'active category name',
  ),
  _ExtraUnique(
    'payment_methods',
    ['name'],
    lowerCase: true,
    onlyWhereNull: 'archived_at',
    label: 'active payment method name',
  ),
  _ExtraUnique(
    'expense_categories',
    ['name'],
    lowerCase: true,
    onlyWhereNull: 'archived_at',
    label: 'active expense category name',
  ),
];

/// Validates a read file completely before anything is written: structure,
/// column names, value types, row rules, uniqueness and relationships.
final class PackageValidator {
  /// Creates the validator.
  const PackageValidator({required this.existing, this.maxIssues = 2000});

  /// The database, for relationship and conflict checks.
  final ExistingData existing;

  /// Stops collecting row issues after this many (a huge broken file would
  /// otherwise flood memory).
  final int maxIssues;

  /// Validates [file].
  Future<ValidationResult> validate(ReadPackage file) async {
    final issues = <ImportIssue>[
      for (final w in file.warnings) ImportIssue.warning(w),
    ];
    ValidationResult fail(
      ModuleDef? module,
      int version,
      List<ImportIssue> more,
    ) => ValidationResult(
      fileName: file.fileName,
      module: module,
      schemaVersion: version,
      sheets: const [],
      issues: [...issues, ...more],
    );

    // ---- manifest and module detection
    final manifest = file.manifest;
    ModuleDef? module;
    var version = kInterchangeSchemaVersion;
    if (manifest == null) {
      module = file.moduleHint;
      if (module == null) {
        return fail(null, 0, [
          const ImportIssue.error(
            'This file is not an Inventrix export: it has no manifest or '
            '_meta sheet and its columns match no known sheet.',
          ),
        ]);
      }
      issues.add(
        const ImportIssue.warning(
          'The file has no manifest; the current schema version is assumed.',
        ),
      );
    } else {
      if (!manifest.isInventrix) {
        return fail(null, 0, [
          const ImportIssue.error(
            'The metadata does not identify an Inventrix export.',
          ),
        ]);
      }
      version = manifest.schemaVersion ?? 0;
      final fmt = manifest.formatVersion ?? 0;
      if (fmt > kInterchangeFormatVersion) {
        return fail(null, version, [
          ImportIssue.error(
            'The file uses container format $fmt, newer than this app '
            'understands ($kInterchangeFormatVersion). Update Inventrix.',
          ),
        ]);
      }
      if (version > kInterchangeSchemaVersion) {
        return fail(null, version, [
          ImportIssue.error(
            'The file uses schema version $version, newer than this app '
            'understands ($kInterchangeSchemaVersion). Update Inventrix.',
          ),
        ]);
      }
      if (version < 1) {
        return fail(null, version, [
          const ImportIssue.error('The schema version is missing or invalid.'),
        ]);
      }
      module = interchangeModule(manifest.moduleId ?? '');
      if (module == null) {
        return fail(null, version, [
          ImportIssue.error(
            'Unknown module "${manifest.moduleId}" in the file metadata.',
          ),
        ]);
      }
    }

    // ---- sheets
    final byName = <String, List<RawSheet>>{};
    for (final s in file.sheets) {
      (byName[s.name] ??= []).add(s);
    }
    final structural = <ImportIssue>[];
    for (final e in byName.entries) {
      if (e.value.length > 1) {
        structural.add(
          ImportIssue.error('Sheet "${e.key}" appears more than once.'),
        );
      }
    }
    final expected = module.sheets;
    final partial = manifest == null; // a single CSV file
    for (final s in expected) {
      if (!byName.containsKey(s.sheet) && !partial) {
        final near = byName.keys.where(
          (n) => n.toLowerCase() == s.sheet.toLowerCase(),
        );
        structural.add(
          ImportIssue.error(
            near.isEmpty
                ? 'Expected sheet "${s.sheet}" is missing.'
                : 'Expected sheet "${s.sheet}" but found "${near.first}": '
                      'sheet names are case-sensitive.',
            sheet: s.sheet,
          ),
        );
      }
    }
    for (final n in byName.keys) {
      if (module.sheetNamed(n) == null) {
        structural.add(
          ImportIssue.error(
            'Unexpected sheet "$n" for ${module.label}.',
            sheet: n,
          ),
        );
      }
    }
    if (manifest != null) {
      for (final n in manifest.declaredSheets) {
        if (module.sheetNamed(n) == null) {
          structural.add(
            ImportIssue.error(
              'The metadata declares unknown dataset "$n".',
              sheet: n,
            ),
          );
        }
      }
    }

    // ---- columns
    final usable = <SheetDef, RawSheet>{};
    for (final s in expected) {
      final raw = byName[s.sheet]?.first;
      if (raw == null || (byName[s.sheet]!.length > 1)) {
        continue;
      }
      final problems = _checkHeaders(s, raw);
      structural.addAll(problems);
      if (problems.isEmpty) {
        usable[s] = raw;
      }
    }
    if (structural.isNotEmpty) {
      return fail(module, version, structural);
    }
    if (usable.isEmpty) {
      return fail(module, version, [
        const ImportIssue.error('The file contains no data sheets.'),
      ]);
    }

    // ---- decode rows
    final ordered = [
      for (final s in DependencyResolver.importOrder(module))
        if (usable.containsKey(s)) s,
    ];
    final currency = await existing.currency();
    final defaultScale =
        manifest?.currencyDecimalPlaces ?? currency.decimalPlaces;
    final decoded = <SheetDef, List<_Row>>{};
    for (final s in ordered) {
      final raw = usable[s]!;
      final rows = _decode(s, raw, defaultScale, issues);
      decoded[s] = rows;
      final declared = manifest?.declaredRows(s.sheet);
      final actual = rows.length;
      if (declared != null &&
          declared != actual &&
          !(manifest?.isTemplate ?? false)) {
        issues.add(
          ImportIssue.error(
            'The metadata says ${s.sheet} has $declared rows but the sheet '
            'has $actual: the file is incomplete or was edited.',
            sheet: s.sheet,
          ),
        );
      }
    }

    // ---- keys, uniqueness, relationships
    final pkSets = <String, Set<String>>{};
    Future<Set<String>> dbKeys(String table) async =>
        pkSets[table] ??= await existing.primaryKeys(table);
    final fileKeys = <String, Set<String>>{};
    for (final s in ordered) {
      final pk = s.def.primaryKey;
      final seen = <String>{};
      for (final r in decoded[s]!) {
        if (r.errors.isNotEmpty) {
          continue;
        }
        final k = _key(r.values, pk);
        if (!seen.add(k)) {
          _add(
            issues,
            r,
            s,
            ImportIssue.error(
              'Duplicate primary key ${pk.join(', ')} in the sheet.',
              sheet: s.sheet,
              row: r.number,
              column: pk.first,
              value: '${r.values[pk.first]}',
            ),
          );
        }
      }
      fileKeys[s.table] = {...(fileKeys[s.table] ?? {}), ...seen};
    }
    for (final s in ordered) {
      final d = s.def;
      for (final uk in d.uniqueKeys) {
        final inDb = await existing.uniqueValues(s.table, uk);
        _checkUnique(
          issues,
          s,
          decoded[s]!,
          uk,
          inDb,
          '${uk.map((c) => d.column(c)!.header).join(' + ')}',
        );
      }
      for (final x in _extraUniques.where((x) => x.table == s.table)) {
        final inDb = await existing.uniqueValues(
          s.table,
          x.columns,
          lowerCase: x.lowerCase,
          onlyWhereNull: x.onlyWhereNull,
        );
        _checkUnique(
          issues,
          s,
          decoded[s]!,
          x.columns,
          inDb,
          x.label,
          lowerCase: x.lowerCase,
          onlyWhereNull: x.onlyWhereNull,
        );
      }
      if (s.table == 'tax_profiles') {
        await _checkDefaultProfile(issues, s, decoded[s]!);
      }
    }
    for (final s in ordered) {
      final d = s.def;
      final dbPk = await dbKeys(s.table);
      for (final fk in d.foreignKeys.entries) {
        final col = d.column(fk.key)!;
        final target = fk.value;
        final inFile = fileKeys[target] ?? const <String>{};
        final inDb = await dbKeys(target);
        for (final r in decoded[s]!) {
          if (r.errors.isNotEmpty) {
            continue;
          }
          final v = r.values[fk.key];
          if (v == null) {
            continue;
          }
          final key = '$v';
          if (!inFile.contains(key) && !inDb.contains(key)) {
            _add(
              issues,
              r,
              s,
              ImportIssue.error(
                'Missing relationship: ${col.header} refers to $target '
                '"$key", which is in neither the file nor the database.',
                sheet: s.sheet,
                row: r.number,
                column: col.header,
                value: key,
              ),
            );
          } else if (module.kind == ModuleKind.historical &&
              (s.table == 'sales_invoice_items' ||
                  s.table == 'purchase_invoice_items') &&
              fk.key == 'invoice_id' &&
              !inFile.contains(key) &&
              !dbPk.contains(_key(r.values, d.primaryKey))) {
            _add(
              issues,
              r,
              s,
              ImportIssue.error(
                'The invoice "$key" already exists and is immutable; lines '
                'cannot be added to it.',
                sheet: s.sheet,
                row: r.number,
                column: col.header,
                value: key,
              ),
            );
          }
        }
      }
    }

    // Tax component rows point at a line by a polymorphic item_id.
    for (final s in ordered.where(
      (s) => s.table == 'invoice_item_tax_components',
    )) {
      final itemTable = module.sheets
          .map((x) => x.table)
          .firstWhere((t) => t.endsWith('_invoice_items'), orElse: () => '');
      if (itemTable.isEmpty) {
        continue;
      }
      final inFile = fileKeys[itemTable] ?? const <String>{};
      final inDb = await dbKeys(itemTable);
      for (final r in decoded[s]!) {
        final v = '${r.values['item_id']}';
        if (r.errors.isEmpty && !inFile.contains(v) && !inDb.contains(v)) {
          _add(
            issues,
            r,
            s,
            ImportIssue.error(
              'Missing relationship: item_id refers to a line "$v" that is '
              'in neither the file nor the database.',
              sheet: s.sheet,
              row: r.number,
              column: 'item_id',
              value: v,
            ),
          );
        }
      }
    }

    final result = <ValidatedSheet>[];
    for (final s in ordered) {
      final rows = decoded[s]!;
      result.add(
        ValidatedSheet(
          sheet: s,
          rows: [
            for (final r in rows)
              if (r.errors.isEmpty) r.values,
          ],
          total: rows.length,
          invalid: rows.where((r) => r.errors.isNotEmpty).length,
          existingKeys: await dbKeys(s.table),
        ),
      );
    }
    if (module.kind == ModuleKind.historical) {
      final dup = result.fold<int>(
        0,
        (a, s) =>
            a +
            s.rows
                .where(
                  (r) =>
                      s.existingKeys.contains(_key(r, s.sheet.def.primaryKey)),
                )
                .length,
      );
      if (dup > 0) {
        issues.add(
          ImportIssue.warning(
            '$dup historical record(s) already exist and will be skipped; '
            'posted records are never changed.',
          ),
        );
      }
    }
    return ValidationResult(
      fileName: file.fileName,
      module: module,
      schemaVersion: version,
      sheets: result,
      issues: issues,
    );
  }

  // ------------------------------------------------------------ headers

  List<ImportIssue> _checkHeaders(SheetDef s, RawSheet raw) {
    final out = <ImportIssue>[];
    final headers = raw.headers;
    final expectedCols = [for (final c in s.def.columns) c.header];
    final seen = <String>{};
    for (var i = 0; i < headers.length; i++) {
      final h = headers[i];
      if (h.isEmpty) {
        out.add(
          ImportIssue.error(
            'Column ${i + 1} has an empty header.',
            sheet: s.sheet,
            row: 1,
          ),
        );
      } else if (!seen.add(h)) {
        out.add(
          ImportIssue.error(
            'Duplicate column "$h".',
            sheet: s.sheet,
            row: 1,
            column: h,
          ),
        );
      }
    }
    final missing = expectedCols.where((c) => !seen.contains(c)).toList();
    final extra = [
      for (final h in headers)
        if (h.isNotEmpty && !expectedCols.contains(h)) h,
    ];
    for (final m in missing) {
      final hint = extra.where(
        (e) =>
            _norm(e) == _norm(m) || (missing.length == 1 && extra.length == 1),
      );
      out.add(
        ImportIssue.error(
          hint.isEmpty
              ? 'Missing column "$m".'
              : 'Column mismatch: expected "$m" but found "${hint.first}". '
                    'Columns are never mapped automatically.',
          sheet: s.sheet,
          row: 1,
          column: m,
        ),
      );
    }
    for (final e in extra) {
      if (missing.any((m) => _norm(m) == _norm(e)) ||
          (missing.length == 1 && extra.length == 1)) {
        continue;
      }
      out.add(
        ImportIssue.error(
          'Unexpected column "$e".',
          sheet: s.sheet,
          row: 1,
          column: e,
        ),
      );
    }
    return out;
  }

  static String _norm(String s) =>
      s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');

  // --------------------------------------------------------------- rows

  List<_Row> _decode(
    SheetDef s,
    RawSheet raw,
    int defaultScale,
    List<ImportIssue> issues,
  ) {
    final d = s.def;
    final index = {
      for (var i = 0; i < raw.headers.length; i++) raw.headers[i]: i,
    };
    final result = <_Row>[];
    for (var n = 0; n < raw.rows.length; n++) {
      final cells = raw.rows[n];
      if (cells.every((c) => c.trim().isEmpty)) {
        continue;
      }
      final rowNumber = n + 2;
      String cell(ColumnDef c) {
        final i = index[c.header]!;
        return i < cells.length ? cells[i] : '';
      }

      final values = <String, Object?>{};
      final errors = <ImportIssue>[];
      var scale = defaultScale;
      final scaleName = d.scaleColumn;
      if (scaleName != null) {
        final c = d.column(scaleName)!;
        final r = ValueCodec.decode(c, cell(c));
        if (r.isOk && r.value is int) {
          scale = r.value! as int;
        }
      }
      for (final c in d.columns) {
        final text = cell(c);
        final r = ValueCodec.decode(c, text, moneyScale: scale);
        if (!r.isOk) {
          errors.add(
            ImportIssue.error(
              r.error!,
              sheet: s.sheet,
              row: rowNumber,
              column: c.header,
              value: text,
            ),
          );
        } else {
          values[c.name] = r.value;
        }
      }
      if (errors.isEmpty) {
        final rules = kRowRules[s.table];
        if (rules != null) {
          for (final rule in rules) {
            for (final v in rule(values)) {
              final col = d.column(v.column);
              errors.add(
                ImportIssue.error(
                  v.message,
                  sheet: s.sheet,
                  row: rowNumber,
                  column: col?.header ?? v.column,
                  value: '${values[v.column]}',
                ),
              );
            }
          }
        }
      }
      for (final e in errors) {
        if (issues.length < maxIssues) {
          issues.add(e);
        }
      }
      result.add(_Row(rowNumber, values, errors));
    }
    return result;
  }

  void _add(List<ImportIssue> issues, _Row r, SheetDef s, ImportIssue issue) {
    r.errors.add(issue);
    if (issues.length < maxIssues) {
      issues.add(issue);
    }
  }

  void _checkUnique(
    List<ImportIssue> issues,
    SheetDef s,
    List<_Row> rows,
    List<String> cols,
    Map<String, String> inDb,
    String label, {
    bool lowerCase = false,
    String? onlyWhereNull,
  }) {
    final d = s.def;
    final seen = <String, int>{};
    for (final r in rows) {
      if (r.errors.isNotEmpty) {
        continue;
      }
      if (onlyWhereNull != null && r.values[onlyWhereNull] != null) {
        continue;
      }
      if (cols.any((c) => r.values[c] == null)) {
        continue;
      }
      var k = cols.map((c) => '${r.values[c]}').join('\u0001');
      if (lowerCase) {
        k = k.toLowerCase();
      }
      final first = seen[k];
      if (first != null) {
        _add(
          issues,
          r,
          s,
          ImportIssue.error(
            'Duplicate $label: the same value is on row $first.',
            sheet: s.sheet,
            row: r.number,
            column: d.column(cols.first)!.header,
            value: '${r.values[cols.first]}',
          ),
        );
        continue;
      }
      seen[k] = r.number;
      final holder = inDb[k];
      if (holder != null && holder != _key(r.values, d.primaryKey)) {
        _add(
          issues,
          r,
          s,
          ImportIssue.error(
            'Duplicate $label: already used by another record '
            '($holder) in the database.',
            sheet: s.sheet,
            row: r.number,
            column: d.column(cols.first)!.header,
            value: '${r.values[cols.first]}',
          ),
        );
      }
    }
  }

  Future<void> _checkDefaultProfile(
    List<ImportIssue> issues,
    SheetDef s,
    List<_Row> rows,
  ) async {
    final defaults = rows
        .where((r) => r.errors.isEmpty && r.values['is_default'] == true)
        .toList();
    if (defaults.length > 1) {
      for (final r in defaults.skip(1)) {
        _add(
          issues,
          r,
          s,
          ImportIssue.error(
            'Only one tax profile can be the default.',
            sheet: s.sheet,
            row: r.number,
            column: 'is_default',
            value: 'true',
          ),
        );
      }
    }
    if (defaults.length == 1) {
      final inDb = await existing.uniqueValues(s.table, const [
        'is_default',
      ], onlyWhereTrue: 'is_default');
      final holder = inDb.values.isEmpty ? null : inDb.values.first;
      if (holder != null && holder != '${defaults.first.values['id']}') {
        _add(
          issues,
          defaults.first,
          s,
          ImportIssue.error(
            'The database already has a different default tax profile '
            '($holder).',
            sheet: s.sheet,
            row: defaults.first.number,
            column: 'is_default',
            value: 'true',
          ),
        );
      }
    }
  }
}

class _Row {
  _Row(this.number, this.values, this.errors);

  final int number;
  final Map<String, Object?> values;
  final List<ImportIssue> errors;
}
