import 'package:inventrix/features/data_exchange/interchange/domain/schema/interchange_modules.dart';

/// Orders the sheets of a module so every sheet comes after the sheets it
/// refers to. The order comes from the foreign keys of the real schema, not
/// from a hand-written list.
abstract final class DependencyResolver {
  /// Sheets of [module] in write order. A self reference (a category's
  /// parent) does not count as a dependency; rows of such a table are
  /// ordered by [orderRowsBySelfReference].
  static List<SheetDef> importOrder(ModuleDef module) {
    final byTable = {for (final s in module.sheets) s.table: s};
    final remaining = {...byTable.keys};
    final ordered = <SheetDef>[];
    var guard = 0;
    while (remaining.isNotEmpty && guard++ < 1000) {
      final ready = remaining.where((t) {
        final deps = [
          ...byTable[t]!.def.foreignKeys.values,
          ...byTable[t]!.after,
        ].where((d) => d != t && byTable.containsKey(d));
        return deps.every((d) => !remaining.contains(d));
      }).toList()..sort();
      if (ready.isEmpty) {
        // A cycle: keep the declared order for what is left.
        ordered.addAll(module.sheets.where((s) => remaining.contains(s.table)));
        break;
      }
      for (final t in ready) {
        ordered.add(byTable[t]!);
        remaining.remove(t);
      }
    }
    return ordered;
  }

  /// Orders [rows] so that a row comes after the row its [selfColumn] points
  /// to (parent categories before children, parent jurisdictions before
  /// their children). Rows pointing outside the set keep their place.
  static List<Map<String, Object?>> orderRowsBySelfReference(
    List<Map<String, Object?>> rows,
    String idColumn,
    String selfColumn,
  ) {
    final ids = {for (final r in rows) r[idColumn]};
    final done = <Object?>{};
    final result = <Map<String, Object?>>[];
    var pending = List.of(rows);
    while (pending.isNotEmpty) {
      final next = <Map<String, Object?>>[];
      var progressed = false;
      for (final r in pending) {
        final parent = r[selfColumn];
        if (parent == null || !ids.contains(parent) || done.contains(parent)) {
          result.add(r);
          done.add(r[idColumn]);
          progressed = true;
        } else {
          next.add(r);
        }
      }
      if (!progressed) {
        result.addAll(next);
        break;
      }
      pending = next;
    }
    return result;
  }
}
