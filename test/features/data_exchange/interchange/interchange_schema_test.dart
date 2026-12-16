import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:inventrix/features/data_exchange/interchange/domain/schema/interchange_modules.dart';
import 'package:inventrix/features/data_exchange/interchange/domain/schema/interchange_tables.dart';

/// SQL column names per table, read from the generated Drift code.
Map<String, List<String>> _driftColumns() {
  final src = File(
    '/home/claude/proj/inv/lib/core/database/app_database.g.dart',
  ).readAsStringSync();
  final out = <String, List<String>>{};
  final classes = RegExp(r'class \$\w+Table extends [^{]+\{')
      .allMatches(src)
      .toList();
  for (var i = 0; i < classes.length; i++) {
    final end = i + 1 < classes.length ? classes[i + 1].start : src.length;
    final body = src.substring(classes[i].end, end);
    final name = RegExp(r"static const String \$name = '(\w+)'")
        .firstMatch(body);
    if (name == null) continue;
    final cols = [
      for (final m in RegExp(
        r"GeneratedColumn<\w+>\(\s*'(\w+)'",
      ).allMatches(body))
        m.group(1)!,
    ];
    out[name.group(1)!] = cols;
  }
  return out;
}

void main() {
  final drift = _driftColumns();

  test('the generated Drift schema was found', () {
    expect(drift.containsKey('products'), isTrue);
  });

  group('every exported table matches the Drift schema exactly', () {
    for (final e in kInterchangeTables.entries) {
      test(e.key, () {
        expect(drift.containsKey(e.key), isTrue, reason: 'no such table');
        expect([for (final c in e.value.columns) c.name], equals(drift[e.key]));
      });
    }
  });

  test(
    'primary keys, unique keys and references name real columns / tables',
    () {
      for (final t in kInterchangeTables.values) {
        for (final c in [...t.primaryKey, for (final u in t.uniqueKeys) ...u]) {
          expect(t.column(c), isNotNull, reason: '${t.name}.$c');
        }
        for (final c in t.columns) {
          if (c.ref != null) {
            expect(
              kInterchangeTables.containsKey(c.ref),
              isTrue,
              reason: '${t.name}.${c.name} -> ${c.ref}',
            );
          }
        }
      }
    },
  );

  test('file headers are unique within a table', () {
    for (final t in kInterchangeTables.values) {
      final h = [for (final c in t.columns) c.header];
      expect(h.toSet().length, equals(h.length), reason: t.name);
    }
  });

  test('every module sheet maps to a real table and sheet names are unique per module', () {
    for (final m in kInterchangeModules) {
      expect(
        m.sheets.map((s) => s.sheet).toSet().length,
        equals(m.sheets.length),
        reason: m.id,
      );
      for (final s in m.sheets) {
        expect(
          kInterchangeTables.containsKey(s.table),
          isTrue,
          reason: '${m.id}/${s.sheet}',
        );
      }
    }
  });

  test('every Drift table is exported or deliberately left out', () {
    // Audit trails are hash chained and bound to this device, backup history
    // describes local files, and attachments are binary evidence files; none
    // of them can be restored from a spreadsheet. A new table fails this test
    // until it is added to a package or listed here.
    const leftOut = {
      'audit_events',
      'audit_outbox',
      'audit_export_history',
      'audit_logs',
      'attachments',
      'backup_history',
    };
    final unclassified = drift.keys
        .where(
          (t) => !kInterchangeTables.containsKey(t) && !leftOut.contains(t),
        )
        .toList();
    expect(unclassified, isEmpty);
  });

  test('every exported table belongs to at least one module', () {
    final used = {
      for (final m in kInterchangeModules)
        for (final s in m.sheets) s.table,
    };
    expect(
      kInterchangeTables.keys.where((t) => !used.contains(t)).toList(),
      isEmpty,
    );
  });
}
