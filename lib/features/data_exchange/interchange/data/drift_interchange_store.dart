import 'package:drift/drift.dart';
import 'package:inventrix/core/database/app_database.dart';
import 'package:inventrix/features/data_exchange/interchange/domain/package/dependency_resolver.dart';
import 'package:inventrix/features/data_exchange/interchange/domain/package/package_models.dart';
import 'package:inventrix/features/data_exchange/interchange/domain/ports/interchange_ports.dart';
import 'package:inventrix/features/data_exchange/interchange/domain/schema/column_def.dart';
import 'package:inventrix/features/data_exchange/interchange/domain/schema/interchange_modules.dart';
import 'package:inventrix/features/data_exchange/interchange/domain/schema/interchange_tables.dart';
import 'package:inventrix/features/settings/domain/entities/setting_keys.dart';

/// Reads and writes interchange packages with plain SQL on the open
/// database, using the exact stored types.
///
/// Writing never calls the posting use cases: posted documents, payments and
/// the stock ledger are restored row for row, so nothing is posted twice.
///
/// Documents are restored in two steps, because the database only accepts
/// lines and tax snapshots for a draft invoice: the invoice header is
/// inserted as a draft, its lines and tax components follow, and the header
/// is then updated to its real status. Updates from draft are allowed by the
/// immutability triggers; the finished row is identical to the exported one.
final class DriftInterchangeStore
    implements InterchangeReader, ExistingData, InterchangeWriter {
  /// Creates the store.
  DriftInterchangeStore(this._db);

  final AppDatabase _db;

  /// Variables per INSERT statement (SQLite's classic limit is 999).
  static const int _maxVariables = 900;

  final Map<String, List<Map<String, Object?>>> _pendingFinal = {};

  static const Set<String> _documentHeaders = {
    'sales_invoices',
    'purchase_invoices',
  };

  static const Set<String> _returnTables = {
    'sales_returns',
    'purchase_returns',
  };

  // ------------------------------------------------------------- reading

  @override
  Future<CurrencyInfo> currency() async {
    final rows = await _db
        .customSelect(
          'SELECT key, value FROM app_settings WHERE key IN (?, ?)',
          variables: [
            Variable.withString(SettingKeys.currencyCode),
            Variable.withString(SettingKeys.currencyDecimalPlaces),
          ],
        )
        .get();
    final values = {
      for (final r in rows) r.read<String>('key'): r.read<String>('value'),
    };
    return CurrencyInfo(
      values[SettingKeys.currencyCode] ?? '',
      int.tryParse(values[SettingKeys.currencyDecimalPlaces] ?? '') ?? 2,
    );
  }

  @override
  Future<int> countRows(SheetDef sheet) async {
    final row = await _db
        .customSelect(
          'SELECT COUNT(*) AS n FROM ${sheet.table}${sheet.where ?? ''}',
        )
        .getSingle();
    return row.read<int>('n');
  }

  @override
  Future<List<Map<String, Object?>>> readPage(
    SheetDef sheet, {
    required int limit,
    required int offset,
  }) async {
    final cols = sheet.def.columns.map((c) => '"${c.name}"').join(', ');
    final rows = await _db
        .customSelect(
          'SELECT $cols FROM ${sheet.table}${sheet.where ?? ''}'
          '${sheet.orderBy ?? ''} LIMIT ? OFFSET ?',
          variables: [Variable.withInt(limit), Variable.withInt(offset)],
        )
        .get();
    return [
      for (final r in rows)
        {for (final c in sheet.def.columns) c.name: r.data[c.name]},
    ];
  }

  @override
  Future<Set<String>> primaryKeys(String table) async {
    final pk = kInterchangeTables[table]!.primaryKey;
    final rows = await _db
        .customSelect('SELECT ${pk.map((c) => '"$c"').join(', ')} FROM $table')
        .get();
    return {for (final r in rows) pk.map((c) => '${r.data[c]}').join('\u0001')};
  }

  @override
  Future<Map<String, String>> uniqueValues(
    String table,
    List<String> columns, {
    bool lowerCase = false,
    String? onlyWhereNull,
    String? onlyWhereTrue,
  }) async {
    final pk = kInterchangeTables[table]!.primaryKey;
    final where = <String>[
      for (final c in columns) '"$c" IS NOT NULL',
      if (onlyWhereNull != null) '"$onlyWhereNull" IS NULL',
      if (onlyWhereTrue != null) '"$onlyWhereTrue" = 1',
    ];
    final rows = await _db
        .customSelect(
          'SELECT ${[...pk, ...columns].map((c) => '"$c"').join(', ')} '
          'FROM $table WHERE ${where.join(' AND ')}',
        )
        .get();
    final out = <String, String>{};
    for (final r in rows) {
      var k = columns.map((c) => '${r.data[c]}').join('\u0001');
      if (lowerCase) {
        k = k.toLowerCase();
      }
      out[k] = pk.map((c) => '${r.data[c]}').join('\u0001');
    }
    return out;
  }

  // ------------------------------------------------------------- writing

  @override
  Future<T> inTransaction<T>(Future<T> Function() body) {
    _pendingFinal.clear();
    return _db.transaction(body);
  }

  @override
  Future<TableOutcome> writeRows(
    ModuleDef module,
    SheetDef sheet,
    List<ImportRow> rows,
    ImportMode mode,
    Set<String> existing,
  ) async {
    final def = sheet.def;
    if (_returnTables.contains(sheet.table)) {
      await _finalizeDocuments();
    }
    final pk = def.primaryKey;
    String keyOf(Map<String, Object?> r) =>
        pk.map((c) => '${r[c]}').join('\u0001');
    var ordered = rows;
    for (final self in const {
      'categories': 'parent_id',
      'tax_jurisdictions': 'parent_jurisdiction_id',
    }.entries) {
      if (sheet.table == self.key) {
        ordered = DependencyResolver.orderRowsBySelfReference(
          rows,
          'id',
          self.value,
        );
      }
    }
    final fresh = [
      for (final r in ordered)
        if (!existing.contains(keyOf(r))) r,
    ];
    // Changing the currency or its decimals would silently reinterpret every
    // stored amount, so "update existing" never touches those two settings.
    const protectedKeys = {
      SettingKeys.currencyCode,
      SettingKeys.currencyDecimalPlaces,
    };
    final present = [
      for (final r in ordered)
        if (existing.contains(keyOf(r)) &&
            !(sheet.table == 'app_settings' &&
                protectedKeys.contains(r['key'])))
          r,
    ];
    var updated = 0;
    if (mode == ImportMode.upsert && module.kind == ModuleKind.master) {
      for (final r in present) {
        await _update(sheet.table, def, r);
        updated++;
      }
    }
    if (_documentHeaders.contains(sheet.table)) {
      final drafts = [
        for (final r in fresh)
          {
            ...r,
            'status': 'draft',
            'number': null,
            'posted_at': null,
            'cancelled_at': null,
            'voided_at': null,
            'void_reason': null,
          },
      ];
      await _insert(sheet.table, def, drafts);
      (_pendingFinal[sheet.table] ??= []).addAll([
        for (final r in fresh)
          if (r['status'] != 'draft') r,
      ]);
    } else {
      await _insert(sheet.table, def, fresh);
    }
    return TableOutcome(
      sheet: sheet.sheet,
      inserted: fresh.length,
      updated: updated,
      unchanged: mode == ImportMode.upsert && module.kind == ModuleKind.master
          ? 0
          : present.length,
    );
  }

  @override
  Future<void> finishModule(ModuleDef module) => _finalizeDocuments();

  Future<void> _finalizeDocuments() async {
    for (final e in _pendingFinal.entries) {
      for (final r in e.value) {
        await _db.customStatement(
          'UPDATE ${e.key} SET number = ?, status = ?, posted_at = ?, '
          'cancelled_at = ?, voided_at = ?, void_reason = ?, '
          'updated_at = ? WHERE id = ?',
          [
            r['number'],
            r['status'],
            r['posted_at'],
            r['cancelled_at'],
            r['voided_at'],
            r['void_reason'],
            r['updated_at'],
            r['id'],
          ],
        );
      }
    }
    _pendingFinal.clear();
  }

  Object? _sql(Object? v) => v is bool ? (v ? 1 : 0) : v;

  Future<void> _insert(
    String table,
    TableDef def,
    List<Map<String, Object?>> rows,
  ) async {
    if (rows.isEmpty) {
      return;
    }
    final names = def.columns.map((c) => c.name).toList();
    final perStatement = (_maxVariables ~/ names.length).clamp(1, 500);
    final head =
        'INSERT INTO $table (${names.map((n) => '"$n"').join(', ')}) VALUES ';
    final group = '(${List.filled(names.length, '?').join(', ')})';
    for (var i = 0; i < rows.length; i += perStatement) {
      final chunk = rows.skip(i).take(perStatement).toList();
      await _db.customStatement(
        head + List.filled(chunk.length, group).join(', '),
        [
          for (final r in chunk)
            for (final n in names) _sql(r[n]),
        ],
      );
    }
  }

  Future<void> _update(
    String table,
    TableDef def,
    Map<String, Object?> row,
  ) async {
    final setCols = [
      for (final c in def.columns)
        if (!def.primaryKey.contains(c.name)) c.name,
    ];
    if (setCols.isEmpty) {
      return;
    }
    await _db.customStatement(
      'UPDATE $table SET ${setCols.map((c) => '"$c" = ?').join(', ')} '
      'WHERE ${def.primaryKey.map((c) => '"$c" = ?').join(' AND ')}',
      [
        for (final c in setCols) _sql(row[c]),
        for (final c in def.primaryKey) _sql(row[c]),
      ],
    );
  }
}
