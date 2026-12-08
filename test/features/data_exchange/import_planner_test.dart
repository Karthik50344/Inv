import 'package:flutter_test/flutter_test.dart';
import 'package:inventrix/core/result/result.dart';
import 'package:inventrix/features/data_exchange/domain/entities/data_record.dart';
import 'package:inventrix/features/data_exchange/domain/entities/dataset_spec.dart';
import 'package:inventrix/features/data_exchange/domain/entities/import_models.dart';
import 'package:inventrix/features/data_exchange/domain/entities/tabular_data.dart';
import 'package:inventrix/features/data_exchange/domain/services/dataset_adapter.dart';
import 'package:inventrix/features/data_exchange/domain/services/header_matcher.dart';
import 'package:inventrix/features/data_exchange/domain/services/import_planner.dart';

/// An in-memory dataset: items with a unique SKU, a name, a price, a
/// clearable note and a read-only balance.
class FakeAdapter implements DatasetAdapter {
  FakeAdapter(this.items);

  final List<DataRecord> items;

  static const DatasetSpec datasetSpec = DatasetSpec(
    id: 'items',
    label: 'Items',
    description: 'test',
    titleField: 'name',
    matchKeyFields: ['sku'],
    fields: [
      FieldSpec(key: 'id', label: 'ID', kind: FieldKind.text, technical: true),
      FieldSpec(key: 'sku', label: 'SKU', kind: FieldKind.text),
      FieldSpec(
        key: 'name',
        label: 'Item name',
        kind: FieldKind.text,
        required: true,
      ),
      FieldSpec(key: 'price', label: 'Price', kind: FieldKind.money),
      FieldSpec(
        key: 'note',
        label: 'Note',
        kind: FieldKind.text,
        clearable: true,
      ),
      FieldSpec(
        key: 'balance',
        label: 'Balance',
        kind: FieldKind.money,
        importable: false,
      ),
      FieldSpec(
        key: 'currency',
        label: 'Currency',
        kind: FieldKind.text,
        importable: false,
      ),
    ],
  );

  @override
  DatasetSpec get spec => datasetSpec;

  @override
  String? get currencyCode => 'INR';

  @override
  Future<Result<List<DataRecord>>> records() async => Result.success(items);

  @override
  Future<RowCheck> check(
    Map<String, String> values,
    DataRecord? existing,
  ) async {
    final issues = <RowIssue>[];
    final price = values['price'] ?? '';
    final parsed = price.isEmpty ? 0.0 : double.tryParse(price);
    if (parsed == null || parsed < 0) {
      issues.add(
        const RowIssue(
          row: 0,
          field: 'price',
          code: 'invalid_value',
          message: 'Price must be a number, 0 or more.',
        ),
      );
    }
    return RowCheck(
      issues: issues,
      canonical: {
        ...values,
        'name': (values['name'] ?? '').trim(),
        'price': parsed == null ? price : parsed.toStringAsFixed(2),
      },
    );
  }

  @override
  Map<String, String> uniqueKeys(Map<String, String> values) {
    final sku = (values['sku'] ?? '').trim().toUpperCase();
    return sku.isEmpty ? const {} : {'sku': sku};
  }

  @override
  String? possibleDuplicate(Map<String, String> values, {String? excludeId}) =>
      null;

  @override
  Future<Result<String>> create(Map<String, String> values) async =>
      const Result.success('new');

  @override
  Future<Result<void>> update(String id, Map<String, String> values) async =>
      const Result.success(null);
}

DataRecord item(
  String id,
  String sku,
  String name,
  String price, {
  String note = '',
  String balance = '500.00',
}) => DataRecord(
  id: id,
  version: '1',
  values: {
    'sku': sku,
    'name': name,
    'price': price,
    'note': note,
    'balance': balance,
    'currency': 'INR',
  },
);

TabularData table(List<String> headers, List<List<String>> rows) =>
    TabularData(name: 'items', headers: headers, rows: rows);

Future<ImportPlan> plan(
  FakeAdapter adapter,
  TabularData t, {
  ImportMode mode = ImportMode.addAndUpdate,
  ColumnMapping? mapping,
}) async {
  final result = await const ImportPlanner().plan(
    adapter: adapter,
    table: t,
    mapping:
        mapping ?? HeaderMatcher.autoMap(FakeAdapter.datasetSpec, t.headers),
    mode: mode,
  );
  return result.valueOrNull!;
}

void main() {
  late FakeAdapter adapter;

  setUp(() {
    adapter = FakeAdapter([
      item('i1', 'FR001', 'Apple', '100.00', note: 'red'),
      item('i2', 'FR002', 'Orange', '50.00'),
    ]);
  });

  group('header matching', () {
    test('keys, labels and spacing all map to the same field', () {
      final m = HeaderMatcher.autoMap(FakeAdapter.datasetSpec, [
        'ID',
        'sku',
        'Item Name',
        'PRICE',
      ]);
      expect(m.columns, {'id': 0, 'sku': 1, 'name': 2, 'price': 3});
    });
  });

  group('matching and actions', () {
    test(
      'create, update, unchanged and invalid in one add-and-update file',
      () async {
        final p = await plan(
          adapter,
          table(
            ['sku', 'name', 'price'],
            [
              ['FR001', 'Premium Apple', '120'], // update
              ['FR003', 'Banana', '30'], // create
              ['FR002', 'Orange', '50'], // unchanged
              ['FR004', 'Mango', 'abc'], // invalid
            ],
          ),
        );
        expect(p.rows.map((r) => r.action), [
          RowAction.update,
          RowAction.create,
          RowAction.unchanged,
          RowAction.invalid,
        ]);
        expect(p.rows.first.rowNumber, 2);
        expect(p.rows.first.matchedId, 'i1');
        expect(p.rows.first.changes.map((c) => (c.field, c.before, c.after)), [
          ('name', 'Apple', 'Premium Apple'),
          ('price', '100.00', '120.00'),
        ]);
        expect(
          (p.creates, p.updates, p.unchanged, p.invalid, p.valid, p.totalRows),
          (1, 1, 1, 1, 2, 4),
        );
        expect(p.rows.last.errors.single.field, 'price');
      },
    );

    test('add-only skips existing records and never overwrites them', () async {
      final p = await plan(
        adapter,
        table(
          ['sku', 'name'],
          [
            ['FR001', 'Changed'],
            ['FR009', 'New'],
          ],
        ),
        mode: ImportMode.addOnly,
      );
      expect(p.rows.map((r) => r.action), [RowAction.skip, RowAction.create]);
      expect(p.rows.first.committable, isFalse);
      expect(p.rows.first.issues.single.code, 'skipped_existing');
    });

    test('update-only skips records that do not exist', () async {
      final p = await plan(
        adapter,
        table(
          ['sku', 'name'],
          [
            ['FR001', 'Changed'],
            ['FR009', 'New'],
          ],
        ),
        mode: ImportMode.updateOnly,
      );
      expect(p.rows.map((r) => r.action), [RowAction.update, RowAction.skip]);
    });

    test(
      'the id wins over the business key; an unknown id is an error',
      () async {
        final p = await plan(
          adapter,
          table(
            ['id', 'sku', 'name'],
            [
              ['i2', '', 'Renamed Orange'],
              ['zzz', 'FR001', 'Nope'],
            ],
          ),
        );
        expect(p.rows[0].action, RowAction.update);
        expect(p.rows[0].matchedId, 'i2');
        expect(p.rows[1].action, RowAction.invalid);
        expect(p.rows[1].issues.first.code, 'unknown_id');
      },
    );

    test(
      'the business key is matched without case or spacing issues',
      () async {
        final p = await plan(
          adapter,
          table(
            ['sku', 'name'],
            [
              [' fr001 ', 'Apple X'],
            ],
          ),
        );
        expect(p.rows.single.matchedId, 'i1');
      },
    );

    test('blank rows are ignored', () async {
      final p = await plan(
        adapter,
        table(
          ['sku', 'name'],
          [
            ['', ''],
            ['FR010', 'Pear'],
          ],
        ),
      );
      expect(p.totalRows, 1);
      expect(p.rows.single.rowNumber, 3);
    });
  });

  group('partial updates', () {
    test(
      'only the mapped column changes; everything else is preserved',
      () async {
        final p = await plan(
          adapter,
          table(
            ['sku', 'price'],
            [
              ['FR001', '120'],
            ],
          ),
        );
        final row = p.rows.single;
        expect(row.action, RowAction.update);
        expect(row.changes.map((c) => c.field), ['price']);
        expect(row.values['name'], 'Apple');
        expect(row.values['note'], 'red');
        expect(row.values['balance'], '500.00');
      },
    );

    test('an empty cell keeps the existing value', () async {
      final p = await plan(
        adapter,
        table(
          ['sku', 'name', 'note'],
          [
            ['FR001', 'Apple', ''],
          ],
        ),
      );
      expect(p.rows.single.action, RowAction.unchanged);
      expect(p.rows.single.values['note'], 'red');
    });

    test('[clear] empties a clearable field', () async {
      final p = await plan(
        adapter,
        table(
          ['sku', 'note'],
          [
            ['FR001', '[clear]'],
          ],
        ),
      );
      expect(p.rows.single.action, RowAction.update);
      expect(p.rows.single.values['note'], '');
      expect(p.rows.single.changes.single.after, '');
    });

    test('[clear] on a field that cannot be empty is an error', () async {
      final p = await plan(
        adapter,
        table(
          ['sku', 'name'],
          [
            ['FR001', '[CLEAR]'],
          ],
        ),
      );
      expect(p.rows.single.action, RowAction.invalid);
      expect(p.rows.single.issues.first.code, 'not_clearable');
    });

    test('read-only columns are reported and never imported', () async {
      final p = await plan(
        adapter,
        table(
          ['sku', 'balance'],
          [
            ['FR001', '99999'],
          ],
        ),
      );
      expect(p.fileIssues.any((i) => i.code == 'read_only_column'), isTrue);
      expect(p.rows.single.action, RowAction.unchanged);
      expect(p.rows.single.values['balance'], '500.00');
    });

    test('a different currency in the file is refused', () async {
      final p = await plan(
        adapter,
        table(
          ['sku', 'price', 'currency'],
          [
            ['FR001', '120', 'USD'],
          ],
        ),
      );
      expect(p.rows.single.action, RowAction.invalid);
      expect(p.rows.single.issues.first.code, 'currency_mismatch');
    });
  });

  group('required fields', () {
    test('a new row without a required value is invalid', () async {
      final p = await plan(
        adapter,
        table(
          ['sku', 'name'],
          [
            ['FR020', ''],
          ],
        ),
      );
      expect(p.rows.single.action, RowAction.invalid);
      expect(p.rows.single.issues.first.code, 'required');
    });

    test(
      'a missing required column blocks new records but not updates',
      () async {
        final p = await plan(
          adapter,
          table(
            ['sku', 'price'],
            [
              ['FR001', '120'],
              ['FR030', '5'],
            ],
          ),
        );
        expect(
          p.fileIssues.any((i) => i.code == 'required_column_missing'),
          isTrue,
        );
        expect(p.rows[0].action, RowAction.update);
        expect(p.rows[1].action, RowAction.invalid);
      },
    );

    test('update-only needs an identifier column', () async {
      final p = await plan(
        adapter,
        table(
          ['name'],
          [
            ['Apple'],
          ],
        ),
        mode: ImportMode.updateOnly,
      );
      expect(p.fileIssues.any((i) => i.code == 'no_identifier'), isTrue);
    });
  });

  group('duplicates', () {
    test('the same business key twice in the file', () async {
      final p = await plan(
        adapter,
        table(
          ['sku', 'name'],
          [
            ['FR050', 'Kiwi'],
            ['fr050', 'Kiwi again'],
          ],
        ),
      );
      expect(p.rows[0].action, RowAction.create);
      expect(p.rows[1].action, RowAction.invalid);
      expect(p.rows[1].issues.any((i) => i.code == 'duplicate_row'), isTrue);
    });

    test('the same existing record twice in the file', () async {
      final p = await plan(
        adapter,
        table(
          ['sku', 'price'],
          [
            ['FR001', '110'],
            ['FR001', '120'],
          ],
        ),
      );
      expect(p.rows[0].action, RowAction.update);
      expect(p.rows[1].action, RowAction.invalid);
    });

    test('two identical new rows', () async {
      final p = await plan(
        adapter,
        table(
          ['name', 'price'],
          [
            ['Plum', '10'],
            ['Plum', '10'],
          ],
        ),
      );
      expect(p.rows[0].action, RowAction.create);
      expect(p.rows[1].issues.any((i) => i.code == 'duplicate_row'), isTrue);
    });

    test(
      'renaming a record onto another record business key is refused',
      () async {
        final p = await plan(
          adapter,
          table(
            ['id', 'sku'],
            [
              ['i1', 'FR002'],
            ],
          ),
        );
        expect(p.rows.single.action, RowAction.invalid);
        expect(
          p.rows.single.issues.any((i) => i.code == 'duplicate_key'),
          isTrue,
        );
      },
    );
  });

  group('selection helpers', () {
    test('only create and update rows are committable', () async {
      final p = await plan(
        adapter,
        table(
          ['sku', 'name'],
          [
            ['FR001', 'Changed'],
            ['FR002', 'Orange'],
            ['FR070', 'Fig'],
          ],
        ),
      );
      expect([for (final r in p.rows) r.committable], [true, false, true]);
      expect(p.row(3)!.title, 'Orange');
      expect(p.row(99), isNull);
    });
  });
}
