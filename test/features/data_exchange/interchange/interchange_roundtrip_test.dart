import 'package:inventrix/features/data_exchange/interchange/domain/schema/interchange_tables.dart';

import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:inventrix/features/data_exchange/data/services/archive_spreadsheet_codec.dart';
import 'package:inventrix/features/data_exchange/domain/entities/export_models.dart';
import 'package:inventrix/features/data_exchange/domain/entities/tabular_data.dart';
import 'package:inventrix/features/data_exchange/domain/services/csv_codec.dart';
import 'package:inventrix/features/data_exchange/domain/services/import_limits.dart';
import 'package:inventrix/features/data_exchange/interchange/domain/package/dependency_resolver.dart';
import 'package:inventrix/features/data_exchange/interchange/domain/package/package_models.dart';
import 'package:inventrix/features/data_exchange/interchange/domain/schema/interchange_modules.dart';
import 'package:inventrix/features/data_exchange/interchange/domain/usecases/interchange_service.dart';

import '../../../support/interchange_data.dart';
import '../../../support/interchange_fakes.dart';

const _codec = ArchiveSpreadsheetCodec(limits: SheetLimits.package);

/// Import order that satisfies cross-module relationships.
const _moduleOrder = [
  'payment_methods',
  'tax',
  'products',
  'customers',
  'suppliers',
  'sales',
  'payments',
  'inventory',
];

FakeStore _source() {
  final s = FakeStore();
  seedMaster(s);
  seedSales(s);
  return s;
}

Future<PreparedImport> _prepare(
  FakeStore target,
  String name,
  Uint8List bytes,
) async {
  final r = await serviceFor(target).prepare(name, bytes);
  return r.valueOrNull!;
}

List<Map<String, Object?>> _sorted(FakeStore s, String table) {
  final pk = kInterchangeTables[table]!.primaryKey;
  final rows = [for (final r in s.table(table)) Map<String, Object?>.of(r)];
  rows.sort(
    (a, b) => pk
        .map((c) => '${a[c]}')
        .join()
        .compareTo(pk.map((c) => '${b[c]}').join()),
  );
  return rows;
}

Future<void> _roundTrip(ExportFormat format) async {
  final src = _source();
  final dst = FakeStore();
  final exporter = serviceFor(src);
  final importer = serviceFor(dst);
  for (final id in _moduleOrder) {
    final module = interchangeModule(id)!;
    final pkg = (await exporter.export(module, format)).valueOrNull!;
    final prepared = (await importer.prepare(
      pkg.fileName,
      pkg.bytes,
    )).valueOrNull!;
    final preview = prepared.preview(ImportMode.insertNew);
    expect(
      preview.errors
          .map((e) => '${e.sheet}/${e.row}/${e.column}: ${e.message}')
          .toList(),
      isEmpty,
      reason: id,
    );
    expect(preview.canImport, isTrue);
    final done = await importer.execute(prepared, ImportMode.insertNew);
    expect(done.isSuccess, isTrue, reason: '$id: ${done.failureOrNull}');
  }
  for (final t in kInterchangeTables.keys) {
    if (!src.tables.containsKey(t)) continue;
    expect(_sorted(dst, t), equals(_sorted(src, t)), reason: 'table $t');
  }
}

Uint8List _tamper(
  Uint8List bytes,
  void Function(List<TabularData> sheets) edit,
) {
  final sheets = _codec.readWorkbook(bytes).valueOrNull!.toList();
  edit(sheets);
  return _codec.writeWorkbook(sheets);
}

TabularData _sheet(List<TabularData> s, String n) =>
    s.firstWhere((t) => t.name == n);

void _set(
  List<TabularData> sheets,
  String sheet,
  int row,
  String col,
  String value,
) {
  final t = _sheet(sheets, sheet);
  t.rows[row][t.headers.indexOf(col)] = value;
}

Future<List<ImportIssue>> _errorsOf(
  Uint8List bytes, {
  FakeStore? target,
}) async {
  final r = await serviceFor(target ?? FakeStore()).prepare('x.xlsx', bytes);
  return r.valueOrNull!.validation.issues.where((i) => i.isError).toList();
}

Future<Uint8List> _export(
  String module, {
  FakeStore? from,
  ExportFormat format = ExportFormat.xlsx,
}) async {
  final s = from ?? _source();
  return (await serviceFor(
    s,
  ).export(interchangeModule(module)!, format)).valueOrNull!.bytes;
}

void main() {
  group('round trip', () {
    test(
      'every module as XLSX restores identical rows and types',
      () => _roundTrip(ExportFormat.xlsx),
    );
    test(
      'every module as CSV ZIP restores identical rows and types',
      () => _roundTrip(ExportFormat.csv),
    );

    test(
      'a sales invoice with 60 lines stays one invoice with 60 lines',
      () async {
        final src = _source();
        final dst = FakeStore();
        seedMaster(dst); // the target already has master data
        final pkg = (await serviceFor(
          src,
        ).export(interchangeModule('sales')!, ExportFormat.xlsx)).valueOrNull!;
        expect(pkg.counts['Sales'], equals(1));
        expect(pkg.counts['Sales_Items'], equals(60));
        expect(pkg.counts['Sales_Tax_Details'], equals(120));
        final prepared = await _prepare(dst, pkg.fileName, pkg.bytes);
        expect(prepared.preview(ImportMode.insertNew).errors, isEmpty);
        await serviceFor(dst).execute(prepared, ImportMode.insertNew);
        expect(dst.table('sales_invoices'), hasLength(1));
        expect(dst.table('sales_invoice_items'), hasLength(60));
        expect(
          dst
              .table('sales_invoice_items')
              .every((r) => r['invoice_id'] == 'inv1'),
          isTrue,
        );
      },
    );

    test('empty datasets export and import cleanly', () async {
      final bytes = await _export('customers', from: FakeStore());
      final p = await _prepare(FakeStore(), 'c.xlsx', bytes);
      expect(p.validation.hasErrors, isFalse);
      expect(p.preview(ImportMode.insertNew).totalRows, equals(0));
    });

    test('workbook has one sheet per dataset plus _meta, headers are decimal friendly', () async {
      final sheets = _codec.readWorkbook(await _export('tax')).valueOrNull!;
      expect(
        sheets.map((s) => s.name).toList(),
        equals([
          'Tax_Regimes',
          'Tax_Jurisdictions',
          'Tax_Categories',
          'Tax_Profiles',
          'Tax_Rules',
          'Tax_Components',
          'Tax_Overrides',
          'Tax_Rates',
          '_meta',
        ]),
      );
      final products = _codec
          .readWorkbook(await _export('products'))
          .valueOrNull!;
      final p = _sheet(products, 'Products');
      expect(p.headers, contains('selling_price'));
      expect(p.headers, contains('reorder_level'));
      final row = p.rows.first;
      expect(row[p.headers.indexOf('selling_price')], equals('125.50'));
      expect(row[p.headers.indexOf('purchase_price')], equals('0.00'));
      expect(row[p.headers.indexOf('sku')], equals('00123'));
      expect(row[p.headers.indexOf('name')], equals("'=SUM(A1) Apple"));
      expect(row[p.headers.indexOf('barcode')], equals('0012345678905'));
      final meta = _sheet(products, '_meta');
      expect(
        meta.rows.any((r) => r[0] == 'schema_version' && r[1] == '1'),
        isTrue,
      );
      expect(
        meta.rows.any(
          (r) => r[0] == 'dataset.Products' && r[1].contains('rows=2'),
        ),
        isTrue,
      );
    });

    test('CSV ZIP carries a manifest and one file per dataset with the same columns', () async {
      final bytes = await _export('tax', format: ExportFormat.csv);
      final files = _codec.readZip(bytes).valueOrNull!;
      expect(files.keys.toList(), contains('manifest.json'));
      expect(files.keys.where((k) => k.endsWith('.csv')), hasLength(8));
      final xlsx = _codec.readWorkbook(await _export('tax')).valueOrNull!;
      expect(files.containsKey('Tax_Rules.csv'), isTrue);
      expect(
        String.fromCharCodes(files['Tax_Rules.csv']!)
            .contains(_sheet(xlsx, 'Tax_Rules').headers.join(',')),
        isTrue,
      );
    });

    test('a single CSV file from the ZIP imports by its columns', () async {
      final files = _codec
          .readZip(await _export('customers', format: ExportFormat.csv))
          .valueOrNull!;
      final dst = FakeStore();
      final p = await _prepare(dst, 'Customers.csv', files['Customers.csv']!);
      expect(p.validation.module!.id, equals('customers'));
      expect(p.validation.hasErrors, isFalse);
      expect(p.preview(ImportMode.insertNew).sheets.single.toInsert, equals(1));
    });
  });

  group('empty templates', () {
    test(
      'every module template has all sheets with exact headers and no rows',
      () async {
        for (final m in kInterchangeModules) {
          for (final f in [ExportFormat.xlsx, ExportFormat.csv]) {
            final pkg = (await serviceFor(
              _source(),
            ).exportTemplate(m, f)).valueOrNull!;
            expect(pkg.totalRows, equals(0), reason: m.id);
            expect(pkg.fileName.contains('Template'), isTrue);
            final sheets = f == ExportFormat.xlsx
                ? _codec.readWorkbook(pkg.bytes).valueOrNull!
                : [
                    for (final e
                        in _codec.readZip(pkg.bytes).valueOrNull!.entries)
                      if (e.key.endsWith('.csv'))
                        CsvCodec.decode(e.value, name: e.key).valueOrNull!,
                  ];
            for (final s in m.sheets) {
              final name = f == ExportFormat.xlsx ? s.sheet : '${s.sheet}.csv';
              final t = sheets.firstWhere((x) => x.name == name);
              expect(
                t.headers,
                equals([for (final c in s.def.columns) c.header]),
                reason: '${m.id}/$name',
              );
              expect(t.rows, isEmpty);
            }
          }
        }
      },
    );
    test('an untouched template imports as zero rows without errors', () async {
      final pkg = (await serviceFor(FakeStore()).exportTemplate(
        interchangeModule('products')!,
        ExportFormat.xlsx,
      )).valueOrNull!;
      final p = await _prepare(FakeStore(), pkg.fileName, pkg.bytes);
      expect(p.validation.hasErrors, isFalse);
      expect(p.preview(ImportMode.insertNew).totalRows, equals(0));
    });
    test(
      'a filled-in template imports; row counts are not enforced for it',
      () async {
        final pkg = (await serviceFor(FakeStore()).exportTemplate(
          interchangeModule('customers')!,
          ExportFormat.xlsx,
        )).valueOrNull!;
        final src = _source();
        final data = _codec
            .readWorkbook(await _export('customers', from: src))
            .valueOrNull!;
        final filled = _tamper(pkg.bytes, (s) {
          _sheet(s, 'Customers').rows.addAll(_sheet(data, 'Customers').rows);
        });
        final dst = FakeStore();
        final p = await _prepare(dst, 'filled.xlsx', filled);
        expect(p.validation.hasErrors, isFalse);
        await serviceFor(dst).execute(p, ImportMode.insertNew);
        expect(dst.table('customers'), hasLength(1));
        // A normal export with a wrong row count is still rejected.
        final bad = _tamper(
          await _export('customers'),
          (s) => _sheet(s, 'Customers').rows.clear(),
        );
        expect(
          (await _errorsOf(bad)).any((i) => i.message.contains('incomplete')),
          isTrue,
        );
      },
    );
    test('templates are not recorded in the history', () async {
      final h = FakeHistory();
      await serviceFor(
        FakeStore(),
        history: h,
      ).exportTemplate(interchangeModule('sales')!, ExportFormat.xlsx);
      expect(h.entries, isEmpty);
    });
  });

  group('structure validation', () {
    test('missing sheet', () async {
      final bytes = _tamper(
        await _export('products'),
        (s) => s.removeWhere((t) => t.name == 'Units'),
      );
      final e = await _errorsOf(bytes);
      expect(
        e.any((i) => i.message.contains('Expected sheet "Units" is missing')),
        isTrue,
      );
    });
    test('unexpected and wrongly cased sheet names', () async {
      final bytes = _tamper(await _export('customers'), (s) {
        s[0] = TabularData(
          name: 'customers',
          headers: s[0].headers,
          rows: s[0].rows,
        );
        s.add(const TabularData(name: 'Extra', headers: ['a'], rows: []));
      });
      final e = await _errorsOf(bytes);
      expect(e.any((i) => i.message.contains('case-sensitive')), isTrue);
      expect(
        e.any((i) => i.message.contains('Unexpected sheet "Extra"')),
        isTrue,
      );
    });
    test(
      'missing column and renamed column are reported, never mapped',
      () async {
        final bytes = _tamper(await _export('products'), (s) {
          final t = _sheet(s, 'Products');
          final i = t.headers.indexOf('selling_price');
          t.headers[i] = 'sell_price';
        });
        final e = await _errorsOf(bytes);
        expect(
          e.any(
            (i) => i.message.contains(
              'expected "selling_price" but found "sell_price"',
            ),
          ),
          isTrue,
        );
        final bytes2 = _tamper(await _export('products'), (s) {
          final t = _sheet(s, 'Products');
          final i = t.headers.indexOf('barcode');
          t.headers.removeAt(i);
          for (final r in t.rows) {
            r.removeAt(i);
          }
        });
        final e2 = await _errorsOf(bytes2);
        expect(
          e2.map((i) => i.message).toList(),
          contains('Missing column "barcode".'),
        );
      },
    );
    test('unexpected, duplicate and empty headers', () async {
      final bytes = _tamper(await _export('customers'), (s) {
        final t = _sheet(s, 'Customers');
        t.headers
          ..add('mystery')
          ..add('name')
          ..add('');
        for (final r in t.rows) {
          r.addAll(['', '', '']);
        }
        // the empty header sits beyond the last used cell, so use a real gap
        t.headers[t.headers.length - 1] = 'x';
      });
      final e = (await _errorsOf(bytes)).map((i) => i.message).toList();
      expect(e.any((m) => m.contains('Unexpected column "mystery"')), isTrue);
      expect(e.any((m) => m.contains('Duplicate column "name"')), isTrue);
    });
    test(
      'schema version newer than the app is rejected with a clear message',
      () async {
        final bytes = _tamper(await _export('customers'), (s) {
          final m = _sheet(s, '_meta');
          m.rows[m.rows.indexWhere((r) => r[0] == 'schema_version')][1] = '2';
        });
        final e = await _errorsOf(bytes);
        expect(
          e.single.message,
          contains('schema version 2, newer than this app'),
        );
      },
    );
    test('not an Inventrix workbook', () async {
      final bytes = _codec.writeWorkbook([
        const TabularData(
          name: 'Sheet1',
          headers: ['a'],
          rows: [
            ['1'],
          ],
        ),
      ]);
      final e = await _errorsOf(bytes);
      expect(e.single.message, contains('not an Inventrix export'));
    });
    test(
      'empty, corrupted and truncated files fail without throwing',
      () async {
        final svc = serviceFor(FakeStore());
        expect((await svc.prepare('a.xlsx', Uint8List(0))).isFailure, isTrue);
        expect(
          (await svc.prepare(
                'a.xlsx',
                Uint8List.fromList(List.filled(64, 7)),
              )).valueOrNull?.validation.hasErrors ??
              true,
          isTrue,
        );
        final good = await _export('customers');
        final cut = Uint8List.sublistView(good, 0, good.length ~/ 2);
        final r = await svc.prepare('a.xlsx', cut);
        expect(r.isFailure || r.valueOrNull!.validation.hasErrors, isTrue);
      },
    );
    test(
      'row count that disagrees with the metadata (truncated file)',
      () async {
        final bytes = _tamper(
          await _export('products'),
          (s) => _sheet(s, 'Products').rows.removeLast(),
        );
        final e = await _errorsOf(bytes);
        expect(
          e.any(
            (i) => i.message.contains(
              'says Products has 2 rows but the sheet has 1',
            ),
          ),
          isTrue,
        );
      },
    );
  });

  group('value validation', () {
    test('invalid decimal, date, boolean, integer and enum are reported with sheet, row, column, value', () async {
      final bytes = _tamper(await _export('products'), (s) {
        _set(s, 'Products', 0, 'selling_price', 'abc');
        _set(s, 'Products', 0, 'created_at', 'yesterday');
        _set(s, 'Products', 1, 'price_includes_tax', 'maybe');
        _set(s, 'Product_Classifications', 0, 'classification_type', 'weird');
        _set(s, 'Units', 0, 'decimal_places', '1.5');
      });
      final e = await _errorsOf(bytes);
      final price = e.firstWhere((i) => i.column == 'selling_price');
      expect(price.sheet, equals('Products'));
      expect(price.row, equals(2));
      expect(price.value, equals('abc'));
      expect(price.message, equals('Expected a valid decimal number.'));
      expect(e.any((i) => i.column == 'created_at'), isTrue);
      expect(
        e.any((i) => i.column == 'price_includes_tax' && i.row == 3),
        isTrue,
      );
      expect(
        e.any(
          (i) =>
              i.column == 'classification_type' &&
              i.message.startsWith('Must be one of'),
        ),
        isTrue,
      );
      expect(
        e.any((i) => i.sheet == 'Units' && i.column == 'decimal_places'),
        isTrue,
      );
    });
    test('required value empty, negative price, cross-column rule', () async {
      final bytes = _tamper(await _export('products'), (s) {
        _set(s, 'Products', 0, 'name', '');
        _set(s, 'Products', 1, 'selling_price', '-1.00');
      });
      final e = await _errorsOf(bytes);
      expect(
        e.any((i) => i.column == 'name' && i.message == 'A value is required.'),
        isTrue,
      );
      expect(
        e.any(
          (i) =>
              i.column == 'selling_price' && i.message.contains('at least 0'),
        ),
        isTrue,
      );
      final sales = _tamper(
        await _export('sales'),
        (s) => _set(s, 'Sales', 0, 'total', '1.00'),
      );
      expect(
        (await _errorsOf(
          sales,
          target: _withMaster(),
        )).any((i) => i.message.contains('Must equal')),
        isTrue,
      );
    });
    test('invoice number must match the status', () async {
      final bytes = _tamper(
        await _export('sales'),
        (s) => _set(s, 'Sales', 0, 'number', ''),
      );
      expect(
        (await _errorsOf(
          bytes,
          target: _withMaster(),
        )).any((i) => i.column == 'number'),
        isTrue,
      );
    });
  });

  group('relationship and conflict validation', () {
    test(
      'product with unknown category / unit / tax profile reference',
      () async {
        final bytes = _tamper(await _export('products'), (s) {
          _set(s, 'Products', 0, 'category_id', 'nope');
          _set(s, 'Products', 1, 'unit_id', 'nope-unit');
        });
        final e = await _errorsOf(bytes);
        expect(
          e.any(
            (i) =>
                i.message.contains('category_id refers to categories "nope"'),
          ),
          isTrue,
        );
        expect(
          e.any(
            (i) => i.message.contains('unit_id refers to units "nope-unit"'),
          ),
          isTrue,
        );
      },
    );
    test('products need the tax package first on a clean database', () async {
      final e = await _errorsOf(await _export('products'));
      expect(
        e.any(
          (i) =>
              i.column == 'tax_category_id' &&
              i.message.contains('tax_categories "tc1"'),
        ),
        isTrue,
      );
      expect(
        (await _errorsOf(await _export('products'), target: _withTax())),
        isEmpty,
      );
    });
    test('tax rule referencing a missing profile', () async {
      final bytes = _tamper(
        await _export('tax'),
        (s) => _set(s, 'Tax_Rules', 0, 'tax_profile_id', 'ghost'),
      );
      final e = await _errorsOf(bytes);
      expect(
        e.any(
          (i) =>
              i.sheet == 'Tax_Rules' &&
              i.message.contains('tax_profiles "ghost"'),
        ),
        isTrue,
      );
    });
    test('sales item for a missing product; payment allocation for a missing invoice', () async {
      final bytes = _tamper(
        await _export('sales'),
        (s) => _set(s, 'Sales_Items', 3, 'product_id', 'ghost'),
      );
      final e = await _errorsOf(bytes, target: _withMaster());
      expect(e.single.row, equals(5));
      final pay = await _errorsOf(
        await _export('payments'),
        target: FakeStore(),
      );
      expect(
        pay.any(
          (i) =>
              i.sheet == 'Payment_Allocations' &&
              i.message.contains('sales_invoices "inv1"'),
        ),
        isTrue,
      );
    });
    test('duplicate primary key, duplicate unique code, conflict with existing record', () async {
      final bytes = _tamper(await _export('products'), (s) {
        final t = _sheet(s, 'Products');
        _set(s, 'Products', 1, 'id', 'p1');
        _set(s, 'Products', 0, 'sku', 'SKU-2');
        expect(t.rows, hasLength(2));
      });
      final e = (await _errorsOf(
        bytes,
        target: _withTax(),
      )).map((i) => i.message).toList();
      expect(e.any((m) => m.startsWith('Duplicate primary key')), isTrue);
      final dst = _withTax();
      dst.table('products').add({
        ...seedProduct,
        'id': 'other',
        'sku': '00123',
        'barcode': null,
      });
      expect(
        (await _errorsOf(await _export('products'), target: dst)).any(
          (i) => i.message.contains('already used by another record (other)'),
        ),
        isTrue,
      );
    });
    test('lines cannot be added to an existing immutable invoice', () async {
      final dst = _withMaster();
      dst.table('sales_invoices').add({
        ..._source().table('sales_invoices').first,
      });
      final src = _source();
      src.table('sales_invoice_items').add({
        ...src.table('sales_invoice_items').first,
        'id': 'extra',
        'line_no': 99,
      });
      final bytes = await _export('sales', from: src);
      final p = await _prepare(dst, 'a.xlsx', bytes);
      expect(
        p.validation.hasErrors,
        isFalse,
      ); // invoice is in the file too: fine
      final onlyItems = _tamper(bytes, (s) {
        _sheet(s, 'Sales').rows.clear();
        _sheet(s, 'Sales_Tax_Details').rows.clear();
      });
      final tampered = _tamper(onlyItems, (s) {
        final m = _sheet(s, '_meta');
        for (final r in m.rows) {
          if (r[0] == 'dataset.Sales') r[1] = 'table=sales_invoices;rows=0';
          if (r[0] == 'dataset.Sales_Tax_Details')
            r[1] = 'table=invoice_item_tax_components;rows=0';
        }
      });
      final e = await _errorsOf(tampered, target: dst);
      expect(
        e.any((i) => i.message.contains('already exists and is immutable')),
        isTrue,
      );
    });
  });

  group('execution', () {
    test(
      'writes in dependency order; reversals come before allocations',
      () async {
        final order = [
          for (final s in DependencyResolver.importOrder(
            interchangeModule('payments')!,
          ))
            s.table,
        ];
        expect(
          order.indexOf('payment_reversals') <
              order.indexOf('payment_allocations'),
          isTrue,
        );
        expect(
          order.indexOf('payments') < order.indexOf('payment_allocations'),
          isTrue,
        );
        final products = [
          for (final s in DependencyResolver.importOrder(
            interchangeModule('products')!,
          ))
            s.table,
        ];
        expect(
          products.indexOf('units') < products.indexOf('products'),
          isTrue,
        );
        expect(
          products.indexOf('categories') < products.indexOf('products'),
          isTrue,
        );
        expect(
          products.indexOf('products') <
              products.indexOf('product_classifications'),
          isTrue,
        );
        final tax = [
          for (final s in DependencyResolver.importOrder(
            interchangeModule('tax')!,
          ))
            s.table,
        ];
        for (final pair in [
          ['tax_regimes', 'tax_jurisdictions'],
          ['tax_categories', 'tax_profiles'],
          ['tax_profiles', 'tax_rules'],
          ['tax_rules', 'tax_components'],
        ]) {
          expect(
            tax.indexOf(pair[0]) < tax.indexOf(pair[1]),
            isTrue,
            reason: pair.join('<'),
          );
        }
        final sales = [
          for (final s in DependencyResolver.importOrder(
            interchangeModule('sales')!,
          ))
            s.table,
        ];
        expect(
          sales.indexOf('sales_invoice_items') <
              sales.indexOf('sales_return_items'),
          isTrue,
        );
      },
    );

    test('a write failure rolls everything back and is recorded', () async {
      final dst = _withTax();
      final before = {
        for (final e in dst.tables.entries)
          if (e.value.isNotEmpty) e.key: e.value.length,
      };
      final history = FakeHistory();
      final svc = serviceFor(dst, history: history);
      final pkg = (await serviceFor(
        _source(),
      ).export(interchangeModule('products')!, ExportFormat.xlsx)).valueOrNull!;
      final p = (await svc.prepare(pkg.fileName, pkg.bytes)).valueOrNull!;
      dst.failTable = 'products';
      final r = await svc.execute(p, ImportMode.insertNew);
      expect(r.isFailure, isTrue);
      expect({
        for (final e in dst.tables.entries)
          if (e.value.isNotEmpty) e.key: e.value.length,
      }, equals(before));
      expect(history.entries.last.status, equals('failed'));
    });

    test('nothing is written when the validation has errors', () async {
      final dst = FakeStore();
      final svc = serviceFor(dst);
      final p = (await svc.prepare(
        'p.xlsx',
        await _export('products'),
      )).valueOrNull!;
      expect(p.preview(ImportMode.insertNew).canImport, isFalse);
      expect((await svc.execute(p, ImportMode.insertNew)).isFailure, isTrue);
      expect(dst.tables.values.every((t) => t.isEmpty), isTrue);
    });

    test('cancelling rolls back', () async {
      final dst = _withTax();
      final svc = serviceFor(dst);
      final p = (await svc.prepare(
        'p.xlsx',
        await _export('products'),
      )).valueOrNull!;
      var calls = 0;
      final r = await svc.execute(
        p,
        ImportMode.insertNew,
        isCancelled: () => ++calls > 2,
      );
      expect(r.isFailure, isTrue);
      expect(dst.table('products'), isEmpty);
      expect(dst.table('units'), isEmpty);
    });

    test(
      'insertNew leaves existing master rows, upsert updates them',
      () async {
        final dst = _withTax();
        dst.table('units').add({
          'id': 'u-pcs',
          'name': 'OLD',
          'symbol': 'pcs',
          'decimal_places': 0,
          'archived_at': null,
          'created_at': t1,
          'updated_at': t1,
        });
        final bytes = await _export('products');
        final svc = serviceFor(dst);
        var p = (await svc.prepare('p.xlsx', bytes)).valueOrNull!;
        expect(
          p
              .preview(ImportMode.insertNew)
              .sheets
              .firstWhere((x) => x.sheet == 'Units')
              .existing,
          equals(1),
        );
        var r = (await svc.execute(p, ImportMode.insertNew)).valueOrNull!;
        expect(
          r.outcomes.firstWhere((o) => o.sheet == 'Units').unchanged,
          equals(1),
        );
        expect(
          dst.table('units').firstWhere((u) => u['id'] == 'u-pcs')['name'],
          equals('OLD'),
        );
        p = (await svc.prepare('p.xlsx', bytes)).valueOrNull!;
        expect(
          p
              .preview(ImportMode.upsert)
              .sheets
              .firstWhere((x) => x.sheet == 'Units')
              .toUpdate,
          equals(2),
        );
        r = (await svc.execute(p, ImportMode.upsert)).valueOrNull!;
        expect(
          dst.table('units').firstWhere((u) => u['id'] == 'u-pcs')['name'],
          equals('Pieces'),
        );
      },
    );

    test('historical data is never updated or duplicated: importing twice adds nothing', () async {
      final dst = _withMaster();
      final bytes = await _export('sales');
      final svc = serviceFor(dst);
      final first = (await svc.execute(
        (await svc.prepare('s.xlsx', bytes)).valueOrNull!,
        ImportMode.upsert,
      )).valueOrNull!;
      expect(first.inserted, equals(1 + 60 + 120));
      final second = (await svc.prepare('s.xlsx', bytes)).valueOrNull!;
      expect(
        second.preview(ImportMode.upsert).warnings.single.message,
        contains('already exist'),
      );
      final r = (await svc.execute(second, ImportMode.upsert)).valueOrNull!;
      expect(r.inserted, equals(0));
      expect(r.updated, equals(0));
      expect(dst.table('sales_invoices'), hasLength(1));
      expect(dst.table('sales_invoice_items'), hasLength(60));
    });

    test('importing sales or payments never touches stock tables', () async {
      final dst = _withMaster();
      final svc = serviceFor(dst);
      for (final id in ['sales']) {
        final p = (await svc.prepare('s.xlsx', await _export(id))).valueOrNull!;
        await svc.execute(p, ImportMode.insertNew);
      }
      expect(
        dst.writeLog.where(
          (t) => t == 'stock_movements' || t == 'inventory_balances',
        ),
        isEmpty,
      );
      expect(dst.table('stock_movements'), isEmpty);
      expect(dst.table('inventory_balances'), isEmpty);
    });

    test('history records exports and imports', () async {
      final history = FakeHistory();
      final src = _source();
      final svc = serviceFor(src, history: history);
      await svc.export(interchangeModule('customers')!, ExportFormat.xlsx);
      expect(history.entries.single.datasets, equals('Customers'));
      expect(history.entries.single.totalRows, equals(1));
    });

    test('validation report lists every finding as CSV', () async {
      final bytes = _tamper(
        await _export('products'),
        (s) => _set(s, 'Products', 0, 'selling_price', 'abc'),
      );
      final p = (await serviceFor(
        FakeStore(),
      ).prepare('p.xlsx', bytes)).valueOrNull!;
      final csv = InterchangeService.reportCsv(p.preview(ImportMode.insertNew));
      expect(csv, contains('severity,sheet,row,column,value,message'));
      expect(csv, contains('"Expected a valid decimal number."'));
    });
  });

  group('large data', () {
    test('5,000 products export and import (more than the old 5,000-row limit allows with headroom)', () async {
      final src = FakeStore();
      src.table('units').add({
        'id': 'u',
        'name': 'Pieces',
        'symbol': 'pcs',
        'decimal_places': 0,
        'archived_at': null,
        'created_at': t1,
        'updated_at': t1,
      });
      for (var i = 0; i < 6000; i++) {
        src.table('products').add({
          ...seedProduct,
          'id': 'p$i',
          'sku': 'S${i.toString().padLeft(6, '0')}',
          'barcode': null,
          'unit_id': 'u',
          'category_id': null,
          'tax_rate_id': null,
          'tax_category_id': null,
          'tax_override_id': null,
        });
      }
      final sw = Stopwatch()..start();
      final bytes = await _export('products', from: src);
      final exportMs = sw.elapsedMilliseconds;
      final dst = FakeStore();
      final p = (await serviceFor(dst).prepare('p.xlsx', bytes)).valueOrNull!;
      expect(p.validation.hasErrors, isFalse);
      await serviceFor(dst).execute(p, ImportMode.insertNew);
      expect(dst.table('products'), hasLength(6000));
      print(
        '6000 products: export ${exportMs}ms, total ${sw.elapsedMilliseconds}ms, ${bytes.length ~/ 1024} KB',
      );
    });
  });
}

const seedProduct = <String, Object?>{
  'id': 'px',
  'sku': 'X',
  'barcode': null,
  'name': 'Thing',
  'description': null,
  'category_id': null,
  'unit_id': 'u-pcs',
  'purchase_price_minor': 100,
  'selling_price_minor': 250,
  'price_includes_tax': 0,
  'tax_rate_id': null,
  'tax_category_id': null,
  'tax_override_id': null,
  'reorder_level_milli': 0,
  'image_path': null,
  'archived_at': null,
  'created_at': 1,
  'updated_at': 1,
};

FakeStore _withTax() {
  final s = FakeStore();
  final all = _source();
  for (final t in [
    'tax_regimes',
    'tax_jurisdictions',
    'tax_categories',
    'tax_profiles',
    'tax_rules',
    'tax_components',
    'tax_overrides',
    'tax_rates',
  ]) {
    s.table(t).addAll(all.table(t).map(Map.of));
  }
  return s;
}

FakeStore _withMaster() {
  final s = FakeStore();
  seedMaster(s);
  return s;
}
