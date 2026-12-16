import 'package:inventrix/features/data_exchange/interchange/domain/schema/interchange_tables.dart';
import 'package:inventrix/core/services/clock.dart';
import 'package:inventrix/core/services/id_generator.dart';
import 'package:inventrix/core/result/result.dart';
import 'package:inventrix/features/data_exchange/data/services/archive_spreadsheet_codec.dart';
import 'package:inventrix/features/data_exchange/domain/entities/history_entry.dart';
import 'package:inventrix/features/data_exchange/domain/repositories/data_exchange_history_repository.dart';
import 'package:inventrix/features/data_exchange/domain/services/import_limits.dart';
import 'package:inventrix/features/data_exchange/interchange/domain/package/package_builder.dart';
import 'package:inventrix/features/data_exchange/interchange/domain/package/package_models.dart';
import 'package:inventrix/features/data_exchange/interchange/domain/package/package_reader.dart';
import 'package:inventrix/features/data_exchange/interchange/domain/package/package_validator.dart';
import 'package:inventrix/features/data_exchange/interchange/domain/ports/interchange_ports.dart';
import 'package:inventrix/features/data_exchange/interchange/domain/schema/interchange_modules.dart';
import 'package:inventrix/features/data_exchange/interchange/domain/usecases/interchange_service.dart';

/// An in-memory database: table name -> rows keyed by SQL column name.
/// It implements all three ports, so a whole export -> import round trip
/// runs without SQLite. Triggers and CHECK constraints are NOT emulated; the
/// Drift store is covered separately.
final class FakeStore
    implements InterchangeReader, ExistingData, InterchangeWriter {
  FakeStore({this.currency_ = const CurrencyInfo('INR', 2)});

  final CurrencyInfo currency_;
  final Map<String, List<Map<String, Object?>>> tables = {};
  final List<String> writeLog = [];
  bool failOnTable = false;
  String? failTable;
  Map<String, List<Map<String, Object?>>>? _snapshot;

  List<Map<String, Object?>> table(String t) => tables.putIfAbsent(t, () => []);

  List<Map<String, Object?>> _rows(SheetDef s) {
    var rows = table(s.table);
    if (s.where != null) {
      final m = RegExp(r"(\w+) = '(\w+)'").firstMatch(s.where!)!;
      rows = rows.where((r) => r[m.group(1)!] == m.group(2)).toList();
    }
    return rows;
  }

  @override
  Future<CurrencyInfo> currency() async => currency_;

  @override
  Future<int> countRows(SheetDef sheet) async => _rows(sheet).length;

  @override
  Future<List<Map<String, Object?>>> readPage(
    SheetDef sheet, {
    required int limit,
    required int offset,
  }) async {
    final all = _rows(sheet);
    final end = offset + limit > all.length ? all.length : offset + limit;
    return offset >= all.length
        ? []
        : all.sublist(offset, end).map(Map.of).toList();
  }

  String _key(Map<String, Object?> r, List<String> pk) =>
      pk.map((c) => '${r[c]}').join('\u0001');

  @override
  Future<Set<String>> primaryKeys(String t) async {
    final pk = kInterchangeTables[t]!.primaryKey;
    return {for (final r in table(t)) _key(r, pk)};
  }

  @override
  Future<Map<String, String>> uniqueValues(
    String t,
    List<String> columns, {
    bool lowerCase = false,
    String? onlyWhereNull,
    String? onlyWhereTrue,
  }) async {
    final pk = kInterchangeTables[t]!.primaryKey;
    final out = <String, String>{};
    for (final r in table(t)) {
      if (onlyWhereNull != null && r[onlyWhereNull] != null) continue;
      if (onlyWhereTrue != null && r[onlyWhereTrue] != 1) continue;
      if (columns.any((c) => r[c] == null)) continue;
      var k = columns.map((c) => '${r[c]}').join('\u0001');
      if (lowerCase) k = k.toLowerCase();
      out[k] = _key(r, pk);
    }
    return out;
  }

  @override
  Future<T> inTransaction<T>(Future<T> Function() body) async {
    _snapshot = {
      for (final e in tables.entries)
        e.key: [for (final r in e.value) Map.of(r)],
    };
    try {
      return await body();
    } on Object {
      tables
        ..clear()
        ..addAll(_snapshot!);
      rethrow;
    }
  }

  @override
  Future<TableOutcome> writeRows(
    ModuleDef module,
    SheetDef sheet,
    List<ImportRow> rows,
    ImportMode mode,
    Set<String> existing,
  ) async {
    if (failTable == sheet.table) throw StateError('boom in ${sheet.table}');
    writeLog.add(sheet.table);
    final def = sheet.def;
    var ins = 0, upd = 0, same = 0;
    for (final r in rows) {
      final k = _key(r, def.primaryKey);
      final idx = table(sheet.table)
          .indexWhere((e) => _key(e, def.primaryKey) == k);
      final stored = <String, Object?>{
        for (final c in def.columns)
          c.name: r[c.name] is bool
              ? ((r[c.name]! as bool) ? 1 : 0)
              : r[c.name],
      };
      if (idx < 0) {
        table(sheet.table).add(stored);
        ins++;
      } else if (mode == ImportMode.upsert &&
          module.kind == ModuleKind.master) {
        table(sheet.table)[idx] = stored;
        upd++;
      } else {
        same++;
      }
    }
    return TableOutcome(
      sheet: sheet.sheet,
      inserted: ins,
      updated: upd,
      unchanged: same,
    );
  }

  @override
  Future<void> finishModule(ModuleDef module) async =>
      writeLog.add('finish:${module.id}');
}

final class FakeHistory implements DataExchangeHistoryRepository {
  final List<HistoryEntry> entries = [];
  @override
  Future<Result<void>> add(HistoryEntry entry) async {
    entries.add(entry);
    return const Result.success(null);
  }

  @override
  Future<Result<List<HistoryEntry>>> list(
    HistoryKind kind, {
    int limit = 100,
  }) async => Result.success(entries.where((e) => e.kind == kind).toList());

  @override
  Future<Result<HistoryEntry>> getById(String id) async =>
      Result.success(entries.firstWhere((e) => e.id == id));
}

final class _Ids implements IdGenerator {
  int n = 0;
  @override
  String newId() => 'h${n++}';
}

final class _Clock implements Clock {
  @override
  DateTime now() => DateTime.utc(2026, 12, 9, 10, 20, 30);
}

InterchangeService serviceFor(FakeStore store, {FakeHistory? history}) {
  const codec = ArchiveSpreadsheetCodec(limits: SheetLimits.package);
  return InterchangeService(
    builder: PackageBuilder(reader: store, codec: codec, pageSize: 7),
    packageReader: const PackageReader(codec: codec),
    validator: PackageValidator(existing: store),
    writer: store,
    history: history ?? FakeHistory(),
    ids: _Ids(),
    clock: _Clock(),
    source: store,
  );
}
