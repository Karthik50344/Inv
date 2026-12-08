import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inventrix/core/database/drift_transaction_runner.dart';
import 'package:inventrix/core/errors/failure.dart';
import 'package:inventrix/features/categories/domain/usecases/archive_category.dart';
import 'package:inventrix/features/categories/domain/usecases/restore_category.dart';
import 'package:inventrix/features/credit/data/repositories/drift_credit_repository.dart';
import 'package:inventrix/features/credit/domain/usecases/set_credit_limit.dart';
import 'package:inventrix/features/customers/domain/usecases/archive_customer.dart';
import 'package:inventrix/features/customers/domain/usecases/restore_customer.dart';
import 'package:inventrix/features/data_exchange/data/adapters/classification_adapter.dart';
import 'package:inventrix/features/data_exchange/data/adapters/payment_method_adapter.dart';
import 'package:inventrix/features/data_exchange/data/adapters/sql_export_adapter.dart';
import 'package:inventrix/features/payments/data/repositories/drift_payment_method_repository.dart';
import 'package:inventrix/features/payments/domain/entities/party_type.dart';
import 'package:inventrix/features/payments/domain/services/party_directory.dart';
import 'package:inventrix/features/payments/domain/usecases/manage_payment_methods.dart';
import 'package:inventrix/features/product_classification/data/repositories/drift_product_classification_repository.dart';
import 'package:inventrix/features/product_classification/domain/usecases/classification_use_cases.dart';
import 'package:inventrix/features/products/domain/usecases/archive_product.dart';
import 'package:inventrix/features/products/domain/usecases/archive_unit.dart';
import 'package:inventrix/features/products/domain/usecases/restore_product.dart';
import 'package:inventrix/features/products/domain/usecases/restore_unit.dart';
import 'package:inventrix/features/suppliers/domain/usecases/archive_supplier.dart';
import 'package:inventrix/features/suppliers/domain/usecases/restore_supplier.dart';
import 'package:inventrix/core/result/result.dart';
import 'package:inventrix/features/categories/domain/entities/category.dart';
import 'package:inventrix/features/categories/domain/usecases/create_category.dart';
import 'package:inventrix/features/categories/domain/usecases/update_category.dart';
import 'package:inventrix/features/customers/data/repositories/drift_customer_repository.dart';
import 'package:inventrix/features/customers/domain/entities/customer.dart';
import 'package:inventrix/features/customers/domain/usecases/create_customer.dart';
import 'package:inventrix/features/customers/domain/usecases/update_customer.dart';
import 'package:inventrix/features/data_exchange/data/adapters/category_adapter.dart';
import 'package:inventrix/features/data_exchange/data/adapters/party_adapter.dart';
import 'package:inventrix/features/data_exchange/data/adapters/product_adapter.dart';
import 'package:inventrix/features/data_exchange/data/adapters/unit_adapter.dart';
import 'package:inventrix/features/data_exchange/data/repositories/drift_data_exchange_history_repository.dart';
import 'package:inventrix/features/data_exchange/data/services/archive_spreadsheet_codec.dart';
import 'package:inventrix/features/data_exchange/domain/entities/export_models.dart';
import 'package:inventrix/features/data_exchange/domain/entities/history_entry.dart';
import 'package:inventrix/features/data_exchange/domain/entities/import_models.dart';
import 'package:inventrix/features/data_exchange/domain/entities/tabular_data.dart';
import 'package:inventrix/features/data_exchange/domain/services/dataset_registry.dart';
import 'package:inventrix/features/data_exchange/domain/services/header_matcher.dart';
import 'package:inventrix/features/data_exchange/domain/usecases/build_template.dart';
import 'package:inventrix/features/data_exchange/domain/usecases/commit_import.dart';
import 'package:inventrix/features/data_exchange/domain/usecases/export_data.dart';
import 'package:inventrix/features/data_exchange/domain/usecases/load_import_file.dart';
import 'package:inventrix/features/data_exchange/domain/usecases/plan_import.dart';
import 'package:inventrix/features/products/domain/entities/product_filter.dart';
import 'package:inventrix/features/products/domain/services/product_validator.dart';
import 'package:inventrix/features/products/domain/usecases/create_product.dart';
import 'package:inventrix/features/products/domain/usecases/create_unit.dart';
import 'package:inventrix/features/products/domain/usecases/update_product.dart';
import 'package:inventrix/features/products/domain/usecases/update_unit.dart';
import 'package:inventrix/features/suppliers/data/repositories/drift_supplier_repository.dart';
import 'package:inventrix/features/suppliers/domain/usecases/create_supplier.dart';
import 'package:inventrix/features/suppliers/domain/usecases/update_supplier.dart';
import 'package:inventrix/shared/data/drift_audit_log_repository.dart';
import 'package:inventrix/shared/domain/value_objects/money.dart';

import '../support/fakes.dart';
import 'data_test_support.dart';

Uint8List bytes(String text) => Uint8List.fromList(utf8.encode(text));

Money inr(num v) =>
    Money.fromMinor((v * 100).round(), currencyCode: 'INR', decimalPlaces: 2);

/// Import & Export Center on a real in-memory database: real repositories,
/// real validators and use cases.
void main() {
  late DataHarness h;
  late FakeClock clock;
  late DatasetRegistry registry;
  late ExportData exporter;
  late LoadImportFile loader;
  late PlanImport planner;
  late CommitImport committer;
  late BuildTemplate template;
  late DriftDataExchangeHistoryRepository history;
  late DriftAuditLogRepository audit;
  late DriftCustomerRepository customers;
  late DriftSupplierRepository suppliers;
  late DriftCreditRepository credits;
  const codec = ArchiveSpreadsheetCodec();

  Future<int> count(String table) async {
    final rows = await h.db
        .customSelect('SELECT COUNT(*) AS n FROM $table')
        .get();
    return rows.single.read<int>('n');
  }

  ImportPlan? lastPlan;

  Future<ImportPlan> planOf(
    String dataset,
    String csv, {
    ImportMode mode = ImportMode.addAndUpdate,
  }) async {
    final loaded = loader('x.csv', bytes(csv)).valueOrNull!;
    final table = loaded.sheets.single;
    final result = await planner(
      datasetId: dataset,
      table: table,
      mapping: HeaderMatcher.autoMap(
        registry.byId(dataset)!.spec,
        table.headers,
      ),
      mode: mode,
    );
    return lastPlan = result.valueOrNull!;
  }

  Future<Result<ImportOutcome>> commit(ImportPlan p, [Set<int>? rows]) =>
      committer(
        plan: p,
        selectedRows:
            rows ??
            {
              for (final r in p.rows)
                if (r.committable) r.rowNumber,
            },
        fileName: 'x.csv',
        format: 'csv',
      );

  Future<String> exportCsv(String dataset, {ExportSelection? selection}) async {
    final file = (await exporter([
      selection ?? ExportSelection(datasetId: dataset),
    ], ExportFormat.csv)).valueOrNull!;
    return utf8.decode(Uint8List.fromList(file.bytes));
  }

  setUp(() async {
    h = DataHarness();
    await h.db.initialize();
    clock = FakeClock();
    final ids = SequentialIds();
    final tx = DriftTransactionRunner(h.db);
    audit = DriftAuditLogRepository(h.db);
    customers = DriftCustomerRepository(h.db, h.settings);
    suppliers = DriftSupplierRepository(h.db, h.settings);
    history = DriftDataExchangeHistoryRepository(h.db);
    credits = DriftCreditRepository(h.db, h.settings);
    final setLimit = SetCreditLimit(
      credits: credits,
      parties: PartyDirectory(customers: customers, suppliers: suppliers),
      settings: h.settings,
      audit: audit,
      transactions: tx,
      ids: ids,
      clock: clock,
    );
    final classRepo = DriftProductClassificationRepository(h.db);
    final validator = ProductValidator(
      products: h.products,
      categories: h.categories,
      units: h.units,
      taxRates: h.taxRates,
      settings: h.settings,
    );
    registry = DatasetRegistry([
      CategoryAdapter(
        categories: h.categories,
        create: CreateCategory(
          repository: h.categories,
          ids: ids,
          clock: clock,
        ),
        update: UpdateCategory(repository: h.categories, clock: clock),
        archive: ArchiveCategory(repository: h.categories, clock: clock),
        restore: RestoreCategory(repository: h.categories, clock: clock),
      ),
      UnitAdapter(
        units: h.units,
        create: CreateUnit(repository: h.units, ids: ids, clock: clock),
        update: UpdateUnit(repository: h.units, clock: clock),
        archive: ArchiveUnit(repository: h.units, clock: clock),
        restore: RestoreUnit(repository: h.units, clock: clock),
      ),
      ProductAdapter(
        products: h.products,
        categories: h.categories,
        units: h.units,
        taxRates: h.taxRates,
        validator: validator,
        create: CreateProduct(
          validator: validator,
          products: h.products,
          ids: ids,
          clock: clock,
          audit: audit,
          transactions: tx,
        ),
        update: UpdateProduct(
          validator: validator,
          products: h.products,
          clock: clock,
          audit: audit,
          transactions: tx,
          ids: ids,
        ),
        archive: ArchiveProduct(products: h.products, clock: clock),
        restore: RestoreProduct(products: h.products, clock: clock),
        settings: h.settings,
      ),
      ClassificationAdapter(
        products: h.products,
        classifications: classRepo,
        add: AddProductClassification(
          repository: classRepo,
          ids: ids,
          clock: clock,
          audit: audit,
          transactions: tx,
        ),
        update: UpdateProductClassification(
          repository: classRepo,
          clock: clock,
          ids: ids,
          audit: audit,
          transactions: tx,
        ),
        setPrimary: SetPrimaryProductClassification(
          classRepo,
          clock: clock,
          ids: ids,
          audit: audit,
          transactions: tx,
        ),
      ),
      PaymentMethodAdapter(
        methods: DriftPaymentMethodRepository(h.db),
        create: CreatePaymentMethod(
          methods: DriftPaymentMethodRepository(h.db),
          ids: ids,
          clock: clock,
        ),
        setArchived: SetPaymentMethodArchived(
          methods: DriftPaymentMethodRepository(h.db),
          clock: clock,
        ),
      ),
      ...transactionExportAdapters(h.db, h.settings),
      _party(
        'customers',
        () async {
          final r = await customers.search(includeArchived: true);
          return Result.success([
            for (final c in r.valueOrNull!)
              if (!c.isWalkIn)
                PartyView(
                  id: c.id,
                  name: c.name,
                  phone: c.phone,
                  email: c.email,
                  address: c.address,
                  city: c.city,
                  state: c.state,
                  postalCode: c.postalCode,
                  taxId: c.taxId,
                  notes: c.notes,
                  openingBalance: c.openingBalance,
                  updatedAt: c.updatedAt,
                  archived: c.isArchived,
                ),
          ]);
        },
        CreateCustomer(
          repository: customers,
          settings: h.settings,
          ids: ids,
          clock: clock,
        ),
        UpdateCustomer(
          repository: customers,
          settings: h.settings,
          clock: clock,
        ),
        h,
        archive: (id) =>
            ArchiveCustomer(repository: customers, clock: clock)(id),
        restore: (id) =>
            RestoreCustomer(repository: customers, clock: clock)(id),
        creditType: PartyType.customer,
        credits: credits,
        setLimit: setLimit,
      ),
      _supplierParty(suppliers, ids, clock, h, credits, setLimit),
    ]);
    exporter = ExportData(
      registry: registry,
      codec: codec,
      history: history,
      ids: ids,
      clock: clock,
    );
    loader = const LoadImportFile(codec: codec);
    planner = PlanImport(registry: registry);
    committer = CommitImport(
      registry: registry,
      transactions: tx,
      history: history,
      audit: audit,
      ids: ids,
      clock: clock,
    );
    template = BuildTemplate(registry: registry, codec: codec);

    await h.units.create(unit());
    await h.units.create(unit(id: 'u2', symbol: 'kg', places: 3));
    await h.categories.create(category());
    await h.categories.create(category(id: 'c2', name: 'Fruits'));
    await h.products.create(
      product(
        id: 'p1',
        sku: 'SKU-1',
        name: 'Hammer',
        categoryId: 'c1',
        barcode: '1234567890',
      ),
    );
    await h.products.create(
      product(
        id: 'p2',
        sku: 'SKU-2',
        name: 'ஆப்பிள்',
        categoryId: 'c2',
        sellingMinor: 12050,
      ),
    );
    await h.products.create(
      product(id: 'p3', sku: 'SKU-3', name: 'Old saw', archived: t0),
    );
    await customers.create(
      Customer(
        id: 'cu1',
        name: 'Arun Traders',
        phone: '9876543210',
        email: 'arun@example.com',
        taxId: '33ABCDE1234F1Z5',
        openingBalance: inr(250),
        createdAt: t0,
        updatedAt: t0,
      ),
    );
    await customers.create(
      Customer(
        id: 'cu2',
        name: 'Beta Stores',
        openingBalance: inr(0),
        createdAt: t0,
        updatedAt: t0,
      ),
    );
  });
  tearDown(() => h.close());

  group('export', () {
    test('all products with ids, Tamil text and exact money', () async {
      final csv = await exportCsv('products');
      final lines = csv.split('\r\n');
      expect(
        lines.first.replaceFirst('\uFEFF', '').startsWith('id,sku,name'),
        isTrue,
      );
      expect(csv, contains('ஆப்பிள்'));
      expect(csv, contains('120.50'));
      expect(csv, contains('p1,SKU-1,Hammer'));
      expect(csv, contains(',INR,')); // currency is exported for reference
    });

    test('selected records and selected columns only; the id stays', () async {
      final csv = await exportCsv(
        'products',
        selection: const ExportSelection(
          datasetId: 'products',
          ids: {'p2'},
          columns: {'name', 'selling_price'},
        ),
      );
      final t = loader('x.csv', bytes(csv)).valueOrNull!.sheets.single;
      expect(t.headers, ['id', 'name', 'selling_price']);
      expect(t.rows, [
        ['p2', 'ஆப்பிள்', '120.50'],
      ]);
    });

    test('status and search filters', () async {
      Future<List<String>> ids(ExportSelection s) async {
        final t = loader(
          'x.csv',
          bytes(await exportCsv('products', selection: s)),
        ).valueOrNull!.sheets.single;
        return [for (final r in t.rows) r.first];
      }

      expect(
        await ids(
          const ExportSelection(
            datasetId: 'products',
            status: RecordStatus.active,
          ),
        ),
        unorderedEquals(['p1', 'p2']),
      );
      expect(
        await ids(
          const ExportSelection(
            datasetId: 'products',
            status: RecordStatus.archived,
          ),
        ),
        ['p3'],
      );
      expect(
        await ids(const ExportSelection(datasetId: 'products', query: 'hamm')),
        ['p1'],
      );
    });

    test(
      'customers: filtered, walk-in excluded, balance for reference',
      () async {
        final csv = await exportCsv(
          'customers',
          selection: const ExportSelection(
            datasetId: 'customers',
            query: 'arun',
          ),
        );
        expect(csv, contains('Arun Traders'));
        expect(csv, isNot(contains('Beta Stores')));
        expect(csv, isNot(contains('Walk-in')));
        expect(csv, contains('250.00'));
      },
    );

    test('an empty dataset exports only the header row', () async {
      final t = loader(
        'x.csv',
        bytes(await exportCsv('suppliers')),
      ).valueOrNull!.sheets.single;
      expect(t.headers.first, 'id');
      expect(t.rows, isEmpty);
    });

    test(
      'several datasets as CSV go into a ZIP, as XLSX into sheets',
      () async {
        final zip = (await exporter(const [
          ExportSelection(datasetId: 'categories'),
          ExportSelection(datasetId: 'units'),
        ], ExportFormat.csv)).valueOrNull!;
        expect(zip.fileName.endsWith('.zip'), isTrue);
        expect(
          codec
              .readZip(Uint8List.fromList(zip.bytes))
              .valueOrNull!
              .keys
              .toSet(),
          {'categories.csv', 'units.csv'},
        );
        final book = (await exporter(const [
          ExportSelection(datasetId: 'categories'),
          ExportSelection(datasetId: 'units'),
        ], ExportFormat.xlsx)).valueOrNull!;
        final loaded = loader(
          book.fileName,
          Uint8List.fromList(book.bytes),
        ).valueOrNull!;
        expect(loaded.kind, 'xlsx');
        expect(loaded.sheets.map((s) => s.name), ['categories', 'units']);
        expect(book.counts, {'categories': 2, 'units': 2});
      },
    );

    test('text that looks like a formula is guarded in CSV and survives a round trip', () async {
      await h.products.create(
        product(id: 'p9', sku: 'SKU-9', name: '=HYPERLINK("http://x")'),
      );
      final csv = await exportCsv('products');
      expect(csv, contains("'=HYPERLINK"));
      final p = await planOf('products', csv);
      expect(p.rows.where((r) => r.action == RowAction.invalid), isEmpty);
      expect(p.rows.every((r) => r.action == RowAction.unchanged), isTrue);
    });

    test('an XLSX export imports again without changes', () async {
      final file = (await exporter(const [
        ExportSelection(datasetId: 'products'),
      ], ExportFormat.xlsx)).valueOrNull!;
      final t = loader(
        file.fileName,
        Uint8List.fromList(file.bytes),
      ).valueOrNull!.sheets.single;
      final p = (await planner(
        datasetId: 'products',
        table: t,
        mapping: HeaderMatcher.autoMap(
          registry.byId('products')!.spec,
          t.headers,
        ),
        mode: ImportMode.addAndUpdate,
      )).valueOrNull!;
      expect(p.totalRows, 3);
      expect(p.rows.every((r) => r.action == RowAction.unchanged), isTrue);
    });

    test('an export is recorded in the history', () async {
      await exportCsv('products');
      final list = (await history.list(HistoryKind.export)).valueOrNull!;
      expect(list.single.datasets, 'products');
      expect(list.single.totalRows, 3);
      expect(list.single.format, 'csv');
    });
  });

  group('templates and files', () {
    test(
      'blank XLSX template: headers only, guide sheet, imports nothing',
      () async {
        final (name, _, data) = template(
          'products',
          ExportFormat.xlsx,
        ).valueOrNull!;
        expect(name, contains('_template_v1'));
        final sheets = codec.readWorkbook(data).valueOrNull!;
        expect(sheets.map((s) => s.name), ['Template', 'Guide']);
        expect(sheets.first.headers.first, 'id');
        expect(sheets.first.headers, isNot(contains('currency')));
        expect(sheets.first.rows, isEmpty);
        expect(sheets.last.rows.any((r) => r.first == 'sku'), isTrue);
        final p = (await planner(
          datasetId: 'products',
          table: sheets.first,
          mapping: HeaderMatcher.autoMap(
            registry.byId('products')!.spec,
            sheets.first.headers,
          ),
          mode: ImportMode.addAndUpdate,
        )).valueOrNull!;
        expect(p.totalRows, 0);
      },
    );

    test('CSV template is a ZIP with the template and its guide', () {
      final (_, _, data) = template('customers', ExportFormat.csv).valueOrNull!;
      expect(codec.readZip(data).valueOrNull!.keys.toSet(), {
        'customers.csv',
        'customers_guide.csv',
      });
    });

    test('files are checked by content and size', () {
      expect(loader('a.pdf', bytes('x')).isFailure, isTrue);
      expect(loader('a.csv', Uint8List(0)).isFailure, isTrue);
      expect(
        loader('a.csv', Uint8List.fromList([0xFF, 0xFE, 0x00])).isFailure,
        isTrue,
      );
      // an XLSX renamed to .csv is still read as a workbook
      final book = codec.writeWorkbook([
        const TabularData(
          name: 'Sheet',
          headers: ['a'],
          rows: [
            ['1'],
          ],
        ),
      ]);
      expect(loader('renamed.csv', book).valueOrNull!.kind, 'xlsx');
      // a ZIP of CSV files lists its datasets
      final zip = codec.writeZip({
        'a.csv': bytes('id,name\n1,x\n'),
        'b.csv': bytes('id,name\n2,y\n'),
        'readme.txt': bytes('hi'),
      });
      final loaded = loader('pack.zip', zip).valueOrNull!;
      expect(loaded.kind, 'zip');
      expect(loaded.sheets.map((s) => s.name).toSet(), {'a', 'b'});
      // macros are refused
      final macro = Archive()
        ..addFile(ArchiveFile.bytes('xl/vbaProject.bin', [1]))
        ..addFile(
          ArchiveFile.bytes('xl/workbook.xml', utf8.encode('<workbook/>')),
        )
        ..addFile(
          ArchiveFile.bytes('[Content_Types].xml', utf8.encode('<Types/>')),
        );
      expect(
        loader(
          'm.xlsx',
          Uint8List.fromList(ZipEncoder().encode(macro)),
        ).isFailure,
        isTrue,
      );
    });
  });

  group('import: products', () {
    test(
      'changing only the selling price leaves everything else alone',
      () async {
        final stockBefore = await count('stock_movements');
        final p = await planOf('products', 'sku,selling_price\nSKU-1,15.5\n');
        expect(p.rows.single.action, RowAction.update);
        expect(p.rows.single.changes.map((c) => c.field), ['selling_price']);
        final r = await commit(p);
        expect(r.valueOrNull!.updated, 1);
        final after = (await h.products.getById('p1')).valueOrNull!;
        expect(after.sellingPrice, inr(15.5));
        expect(after.purchasePrice, inr(5));
        expect(after.categoryId, 'c1');
        expect(after.barcode, '1234567890');
        expect(after.name, 'Hammer');
        expect(after.reorderLevel.toDecimalString(), '5');
        expect(after.isArchived, isFalse);
        expect(await count('stock_movements'), stockBefore);
        expect(await count('inventory_balances'), 0);
      },
    );

    test('empty cells keep values; [clear] removes the category', () async {
      final keep = await planOf(
        'products',
        'sku,name,category,barcode\nSKU-1,Hammer,,\n',
      );
      expect(keep.rows.single.action, RowAction.unchanged);
      final clear = await planOf(
        'products',
        'sku,category,barcode\nSKU-1,[clear],[clear]\n',
      );
      expect(clear.rows.single.action, RowAction.update);
      await commit(clear);
      final after = (await h.products.getById('p1')).valueOrNull!;
      expect(after.categoryId, isNull);
      expect(after.barcode, isNull);
      expect(after.name, 'Hammer');
    });

    test(
      'new products resolve category, unit and get an automatic SKU',
      () async {
        final p = await planOf(
          'products',
          'name,category,unit,purchase_price,selling_price,reorder_level\n'
              'Mango,Fruits,kg,40,60,2.5\n'
              'Hex bolt,,pcs,1,2,\n',
        );
        expect(p.rows.map((r) => r.action), [
          RowAction.create,
          RowAction.create,
        ]);
        final r = await commit(p);
        expect(r.valueOrNull!.inserted, 2);
        final mango = (await h.products.search(
          const ProductFilter(includeArchived: true),
        )).valueOrNull!.firstWhere((x) => x.name == 'Mango');
        expect(mango.categoryId, 'c2');
        expect(mango.unitId, 'u2');
        expect(mango.sku, isNotEmpty);
        expect(mango.sellingPrice, inr(60));
        expect(mango.reorderLevel.toDecimalString(), '2.5');
        expect(await count('inventory_balances'), 0);
      },
    );

    test('unknown category, unit and tax rate are explained', () async {
      final p = await planOf(
        'products',
        'name,category,unit,tax_rate\n'
            'A,Nope,pcs,\n'
            'B,,zzz,\n'
            'C,,pcs,GST 99%\n',
      );
      expect(p.rows.map((r) => r.action), everyElement(RowAction.invalid));
      expect(p.rows[0].issues.first.code, 'unknown_category');
      expect(p.rows[0].issues.first.suggestion, contains('categories'));
      expect(p.rows[1].issues.first.code, 'unknown_unit');
      expect(p.rows[2].issues.first.code, 'unknown_tax_rate');
      expect((await commit(p)).isFailure, isTrue); // nothing importable
    });

    test('invalid values come from the existing product validator', () async {
      final p = await planOf(
        'products',
        'sku,name,unit,selling_price,purchase_price\n'
            'N1,Bad,pcs,abc,1\n'
            'N2,Neg,pcs,-5,1\n'
            'N3,,pcs,5,1\n',
      );
      expect(p.invalid, 3);
      expect(p.rows[0].errors.first.field, 'selling_price');
      expect(p.rows[2].errors.first.code, 'required');
    });

    test('duplicate SKUs and barcodes', () async {
      final p = await planOf(
        'products',
        'sku,name,unit,barcode\n'
            'N1,One,pcs,\n'
            'n1,One again,pcs,\n'
            'N2,Two,pcs,1234567890\n',
      );
      expect(p.rows[0].action, RowAction.create);
      expect(p.rows[1].action, RowAction.invalid);
      expect(p.rows[1].issues.any((i) => i.code == 'duplicate_row'), isTrue);
      expect(p.rows[2].action, RowAction.invalid); // barcode of Hammer
    });

    test('renaming a product onto another SKU is refused', () async {
      final p = await planOf('products', 'id,sku\np1,SKU-2\n');
      expect(p.rows.single.action, RowAction.invalid);
      expect(
        p.rows.single.issues.any((i) => i.code == 'duplicate_key'),
        isTrue,
      );
    });

    test('stock and currency columns are never imported', () async {
      final p = await planOf(
        'products',
        'sku,quantity,currency,selling_price\nSKU-1,999,INR,11\n',
      );
      final r = p.rows.single;
      expect(r.changes.map((c) => c.field), ['selling_price']);
      await commit(p);
      expect(await count('inventory_balances'), 0);
      expect(await count('stock_movements'), 0);
    });

    test('a file in another currency is refused', () async {
      final p = await planOf(
        'products',
        'sku,selling_price,currency\nSKU-1,11,USD\n',
      );
      expect(p.rows.single.issues.first.code, 'currency_mismatch');
    });

    test('Tamil names import and export back unchanged', () async {
      final p = await planOf(
        'products',
        'name,unit,selling_price\nமாம்பழம்,kg,50\n',
      );
      await commit(p);
      final csv = await exportCsv('products');
      expect(csv, contains('மாம்பழம்'));
    });
  });

  group('import: other datasets', () {
    test('categories: add, update by name and rename by id', () async {
      final p = await planOf(
        'categories',
        'id,name,description\n'
            ',Dairy,Milk and cheese\n'
            ',Tools,Hand tools\n'
            'c2,Fresh fruit,\n',
      );
      expect(p.rows.map((r) => r.action), [
        RowAction.create,
        RowAction.update,
        RowAction.update,
      ]);
      await commit(p);
      final all = (await h.categories.search(includeArchived: true))
          .valueOrNull!;
      expect(all.map((c) => c.name).toSet(), {'Tools', 'Fresh fruit', 'Dairy'});
      expect(all.firstWhere((c) => c.id == 'c1').description, 'Hand tools');
      expect(all.firstWhere((c) => c.id == 'c2').id, 'c2'); // id preserved
    });

    test('units: validation of decimal places and symbol', () async {
      final p = await planOf(
        'units',
        'name,symbol,decimal_places\nBox,box,0\nBad,bad,7\n,x,1\n',
      );
      expect(p.rows.map((r) => r.action), [
        RowAction.create,
        RowAction.invalid,
        RowAction.invalid,
      ]);
      expect((await commit(p)).valueOrNull!.inserted, 1);
    });

    test(
      'customers: new, ambiguous, update by id; balance is protected',
      () async {
        final p = await planOf(
          'customers',
          'id,name,phone,opening_balance\n'
              ',Gamma Mart,9000000001,\n'
              ',Arun Copy,9876543210,\n'
              'cu1,Arun Traders,9111111111,99999\n',
        );
        expect(p.rows[0].action, RowAction.create);
        expect(p.rows[1].action, RowAction.invalid);
        expect(p.rows[1].issues.first.code, 'ambiguous_match');
        expect(p.rows[2].action, RowAction.update);
        expect(p.fileIssues.any((i) => i.code == 'read_only_column'), isTrue);
        await commit(p);
        final c = (await customers.getById('cu1')).valueOrNull!;
        expect(c.phone, '9111111111');
        expect(c.openingBalance, inr(250));
        expect(c.email, 'arun@example.com'); // untouched
        expect(c.taxId, '33ABCDE1234F1Z5');
      },
    );

    test(
      'customers: invalid e-mail, and updating needs an existing id',
      () async {
        final p = await planOf(
          'customers',
          'id,name,email\n,Delta,not-an-email\nnope,Ghost,\n',
        );
        expect(p.rows[0].action, RowAction.invalid);
        expect(p.rows[1].issues.first.code, 'unknown_id');
      },
    );

    test('suppliers import like customers', () async {
      final p = await planOf(
        'suppliers',
        'name,phone\nAcme Supplies,9000000002\n',
      );
      expect((await commit(p)).valueOrNull!.inserted, 1);
      expect(
        (await suppliers.search(includeArchived: true))
            .valueOrNull!
            .single
            .name,
        'Acme Supplies',
      );
    });
  });

  group('commit semantics', () {
    test('only the selected rows are written', () async {
      final p = await planOf('categories', 'name\nAlpha\nBeta\nGamma\n');
      final r = await commit(p, {2, 4});
      expect(r.valueOrNull!.inserted, 2);
      expect(r.valueOrNull!.skipped, 1);
      final names = (await h.categories.search(includeArchived: true))
          .valueOrNull!
          .map((c) => c.name);
      expect(names, containsAll(['Alpha', 'Gamma']));
      expect(names, isNot(contains('Beta')));
    });

    test('nothing selected is refused', () async {
      final p = await planOf('categories', 'name\nAlpha\n');
      expect((await commit(p, <int>{})).isFailure, isTrue);
      expect(await count('data_exchange_history'), 0);
    });

    test('a failing row rolls everything back and the failure is recorded', () async {
      final p = await planOf('categories', 'name\nAlpha\nBeta\nGamma\n');
      // after the preview, someone adds "Beta": row 3 can no longer be created
      await h.categories.create(category(id: 'cx', name: 'Beta'));
      final r = await commit(p);
      expect(r.isFailure, isTrue);
      expect(r.failureOrNull!.message, contains('Row 3'));
      final names = (await h.categories.search(includeArchived: true))
          .valueOrNull!
          .map((c) => c.name);
      expect(names, isNot(contains('Alpha'))); // the first row was rolled back
      expect(names, isNot(contains('Gamma')));
      final failed = (await history.list(HistoryKind.import)).valueOrNull!;
      expect(failed.single.status, 'failed');
      expect(failed.single.message, contains('Nothing was imported'));
      expect(failed.single.inserted, 0);
    });

    test('a record changed after the preview is never overwritten', () async {
      final p = await planOf(
        'categories',
        'name,description\nTools,Hand tools\n',
      );
      expect(p.rows.single.action, RowAction.update);
      await h.categories.update(
        Category(
          id: 'c1',
          name: 'Tools2',
          createdAt: t0,
          updatedAt: t0.add(const Duration(days: 1)),
        ),
      );
      final r = await commit(p);
      expect(r.failureOrNull!.message, contains('changed or removed'));
      final after = (await h.categories.getById('c1')).valueOrNull!;
      expect(after.name, 'Tools2');
      expect(after.description, isNull);
    });

    test(
      'two imports of the same plan at once: one wins, no duplicates',
      () async {
        final p = await planOf('products', 'sku,name,unit\nZ1,Zed,pcs\n');
        final results = await Future.wait([commit(p), commit(p)]);
        expect(results.where((r) => r.isSuccess), hasLength(1));
        final zeds = (await h.products.search(
          const ProductFilter(includeArchived: true),
        )).valueOrNull!.where((x) => x.sku == 'Z1');
        expect(zeds, hasLength(1));
      },
    );

    test('a completed import is in the history and the audit trail', () async {
      final p = await planOf(
        'products',
        'sku,name,unit,selling_price\nSKU-1,Hammer,pcs,11\nN9,New,pcs,5\nSKU-2,ஆப்பிள்,pcs,120.50\n',
      );
      final out = (await commit(p)).valueOrNull!;
      expect(
        (out.inserted, out.updated, out.skipped, out.failed),
        (1, 1, 1, 0),
      );
      final entry = (await history.getById(out.historyId)).valueOrNull!;
      expect(entry.completed, isTrue);
      expect(entry.datasets, 'products');
      expect(entry.fileName, 'x.csv');
      expect(entry.mode, 'addAndUpdate');
      expect(entry.totalRows, 3);
      final events = (await audit.forEntity(
        'data_import',
        out.historyId,
      )).valueOrNull!;
      expect(events.single.action, 'imported');
    });

    test('invalid rows are kept in the error report of the history', () async {
      final p = await planOf('products', 'name,unit\nGood,pcs\nBad,zzz\n');
      final out = (await commit(p)).valueOrNull!;
      expect(out.failed, 1);
      final entry = (await history.getById(out.historyId)).valueOrNull!;
      expect(entry.failed, 1);
      expect(entry.report, contains('unknown_unit'));
      expect(entry.report, contains('row,field,severity,code,message'));
    });

    test('add-only never touches an existing record', () async {
      final p = await planOf(
        'products',
        'sku,name,unit\nSKU-1,Changed,pcs\nNEW1,Fresh,pcs\n',
        mode: ImportMode.addOnly,
      );
      await commit(p);
      expect((await h.products.getById('p1')).valueOrNull!.name, 'Hammer');
      expect(
        (await h.products.search(const ProductFilter(includeArchived: true)))
            .valueOrNull!
            .any((x) => x.name == 'Fresh'),
        isTrue,
      );
    });

    test('update-only never creates a record', () async {
      final before = (await h.products.search(
        const ProductFilter(includeArchived: true),
      )).valueOrNull!.length;
      final p = await planOf(
        'products',
        'sku,name,unit\nSKU-1,Hammer 2,pcs\nNEW1,Fresh,pcs\n',
        mode: ImportMode.updateOnly,
      );
      await commit(p);
      final after = (await h.products.search(
        const ProductFilter(includeArchived: true),
      )).valueOrNull!;
      expect(after.length, before);
      expect(after.firstWhere((x) => x.id == 'p1').name, 'Hammer 2');
    });

    test('a large file imports in one transaction', () async {
      final sb = StringBuffer('name\n');
      for (var i = 0; i < 600; i++) {
        sb.write('Bulk $i\n');
      }
      final p = await planOf('categories', sb.toString());
      expect(p.creates, 600);
      expect((await commit(p)).valueOrNull!.inserted, 600);
      expect(
        (await h.categories.search(includeArchived: true)).valueOrNull!.length,
        602,
      );
    });
  });

  group('status: archive and restore through import', () {
    test(
      'a product is archived, restored and an empty status keeps it',
      () async {
        var p = await planOf('products', 'sku,status\nSKU-1,archived\n');
        expect(p.rows.single.changes.single.after, 'archived');
        await commit(p);
        expect(
          (await h.products.getById('p1')).valueOrNull!.isArchived,
          isTrue,
        );
        p = await planOf('products', 'sku,status,selling_price\nSKU-1,,12\n');
        expect(p.rows.single.values['status'], 'archived'); // kept
        p = await planOf('products', 'sku,status\nSKU-1,active\n');
        await commit(p);
        expect(
          (await h.products.getById('p1')).valueOrNull!.isArchived,
          isFalse,
        );
      },
    );

    test(
      'a new record can be created archived; bad status is refused',
      () async {
        final p = await planOf(
          'categories',
          'name,status\nOld range,archived\nBad,maybe\n',
        );
        expect(p.rows[1].issues.first.field, 'status');
        await commit(p, {2});
        final all = (await h.categories.search(includeArchived: true))
            .valueOrNull!;
        expect(all.firstWhere((c) => c.name == 'Old range').isArchived, isTrue);
      },
    );

    test('the status of the exported file round-trips', () async {
      final csv = await exportCsv('products');
      expect(csv, contains('archived')); // p3
      final p = await planOf('products', csv);
      expect(p.rows.every((r) => r.action == RowAction.unchanged), isTrue);
    });
  });

  group('credit limits of customers and suppliers', () {
    test(
      'a limit is set, changed and cleared through the credit use case',
      () async {
        var p = await planOf('customers', 'id,credit_limit\ncu2,5000\n');
        expect(p.rows.single.action, RowAction.update);
        await commit(p);
        expect(
          (await credits.limitOf(PartyType.customer, 'cu2')).valueOrNull,
          inr(5000),
        );
        p = await planOf('customers', 'id,credit_limit\ncu2,[clear]\n');
        await commit(p);
        expect(
          (await credits.limitOf(PartyType.customer, 'cu2')).valueOrNull,
          isNull,
        );
      },
    );

    test('unlimited credit, and a limit together with it is refused', () async {
      final bad = await planOf(
        'customers',
        'id,credit_limit,credit_unlimited\ncu2,100,yes\n',
      );
      expect(bad.rows.single.issues.first.code, 'conflict');
      final ok = await planOf('customers', 'id,credit_unlimited\ncu2,yes\n');
      await commit(ok);
      expect(
        (await credits.isUnlimited(PartyType.customer, 'cu2')).valueOrNull,
        isTrue,
      );
    });

    test('invalid limits are refused and balances stay protected', () async {
      final p = await planOf(
        'customers',
        'id,credit_limit,opening_balance\ncu1,abc,99999\ncu2,-5,0\n',
      );
      expect(p.rows.every((r) => r.action == RowAction.invalid), isTrue);
      expect(p.rows.first.issues.first.field, 'credit_limit');
      final c = (await customers.getById('cu1')).valueOrNull!;
      expect(c.openingBalance, inr(250));
    });

    test('suppliers use the payable limit', () async {
      await planOf('suppliers', 'name\nAcme\n').then(commit);
      final id = (await suppliers.search(includeArchived: true))
          .valueOrNull!
          .single
          .id;
      final p = await planOf(
        'suppliers',
        'id,name,credit_limit\n$id,Acme,2500\n',
      );
      await commit(p);
      expect(
        (await credits.limitOf(PartyType.supplier, id)).valueOrNull,
        inr(2500),
      );
      expect(await exportCsv('suppliers'), contains('2500.00'));
    });
  });

  group('payment methods', () {
    test('add, archive and restore; renaming is refused', () async {
      var p = await planOf('payment_methods', 'name\nUPI\n');
      await commit(p);
      final upi = (await DriftPaymentMethodRepository(h.db).list(
        includeArchived: true,
      )).valueOrNull!.firstWhere((m) => m.name == 'UPI');
      p = await planOf(
        'payment_methods',
        'id,name,status\n${upi.id},UPI,archived\n',
      );
      await commit(p);
      expect(
        (await DriftPaymentMethodRepository(h.db).getById(upi.id))
            .valueOrNull!
            .isArchived,
        isTrue,
      );
      final rename = await planOf(
        'payment_methods',
        'id,name\n${upi.id},Pay\n',
      );
      expect(rename.rows.single.issues.first.code, 'not_supported');
      expect(await exportCsv('payment_methods'), contains('Cash'));
    });
  });

  group('product classifications (HSN/SAC)', () {
    test('create by SKU, round trip unchanged, update description', () async {
      var p = await planOf(
        'classifications',
        'product_sku,system,code,type,description,is_primary\n'
            'SKU-1,hsn,0808.10,goods,Fresh apples,yes\n',
      );
      expect(p.rows.single.action, RowAction.create);
      expect(p.rows.single.values['code'], '080810');
      await commit(p);
      final csv = await exportCsv('classifications');
      expect(csv, contains('080810'));
      p = await planOf('classifications', csv);
      expect(p.rows.single.action, RowAction.unchanged);
      p = await planOf(
        'classifications',
        'product_sku,system,code,type,description\n'
            'SKU-1,hsn,080810,goods,Premium apples\n',
      );
      expect(p.rows.single.action, RowAction.update);
      expect(p.rows.single.changes.single.field, 'description');
    });

    test('unknown product, wrong type and a move are refused', () async {
      final p = await planOf(
        'classifications',
        'product_sku,system,code,type\n'
            'NOPE,hsn,080810,goods\n'
            'SKU-1,sac,998314,goods\n',
      );
      expect(p.rows[0].issues.first.code, 'unknown_product');
      expect(p.rows[1].action, RowAction.invalid); // SAC is for services
    });
  });

  group('layout version and dates', () {
    test('a template of another layout version is refused', () async {
      final (_, _, data) = template('products', ExportFormat.xlsx).valueOrNull!;
      final sheets = codec.readWorkbook(data).valueOrNull!;
      final guide = sheets.last;
      final changed = TabularData(
        name: guide.name,
        headers: guide.headers,
        rows: [
          for (final r in guide.rows)
            r[1] == 'Template version' ? [...r.sublist(0, 4), '2', r[5]] : r,
        ],
      );
      final file = loader(
        'old.xlsx',
        codec.writeWorkbook([sheets.first, changed]),
      ).valueOrNull!;
      expect(file.templateVersions['products'], 2);
      final plan = (await planner(
        datasetId: 'products',
        table: file.sheets.first,
        mapping: const ColumnMapping({}),
        mode: ImportMode.addAndUpdate,
        templateVersion: file.templateVersions['products'],
      )).valueOrNull!;
      expect(plan.fileIssues.single.code, 'layout_version');
      expect(plan.rows, isEmpty);
    });

    test('the current template version is accepted', () async {
      final (_, _, data) = template('products', ExportFormat.xlsx).valueOrNull!;
      final file = loader('t.xlsx', data).valueOrNull!;
      expect(file.templateVersions, {'products': 1});
    });
  });

  group('transaction exports are export only', () {
    test(
      'every transaction dataset exports (header only when empty)',
      () async {
        for (final id in [
          'sales_invoices',
          'purchase_invoices',
          'sales_returns',
          'purchase_returns',
          'payments',
          'expenses',
          'stock_movements',
        ]) {
          final t = loader(
            'x.csv',
            bytes(await exportCsv(id)),
          ).valueOrNull!.sheets.single;
          expect(t.headers.first, 'id', reason: id);
          expect(t.rows, isEmpty, reason: id);
        }
      },
    );

    test('they cannot be imported and have no template', () async {
      final r = await planner(
        datasetId: 'payments',
        table: const TabularData(name: 'x', headers: ['id'], rows: []),
        mapping: const ColumnMapping({}),
        mode: ImportMode.addAndUpdate,
      );
      expect(r.failureOrNull, isA<ValidationFailure>());
      expect(template('payments', ExportFormat.xlsx).isFailure, isTrue);
    });
  });

  group('schema', () {
    test('the history table exists with its checks', () async {
      expect(await count('data_exchange_history'), 0);
      final r = await h.db
          .customStatement(
            "INSERT INTO data_exchange_history (id, kind, datasets, file_name, status, started_at, finished_at) VALUES ('a','bogus','x','f','completed',1,1)",
          )
          .then((_) => false)
          .catchError((_) => true);
      expect(r, isTrue);
    });
  });
}

/// Builds a customer / supplier adapter around a repository for the tests.
PartyAdapter _party(
  String id,
  Future<Result<List<PartyView>>> Function() load,
  CreateCustomer create,
  UpdateCustomer update,
  DataHarness h, {
  required Future<Result<void>> Function(String) archive,
  required Future<Result<void>> Function(String) restore,
  required PartyType creditType,
  required DriftCreditRepository credits,
  required SetCreditLimit setLimit,
}) => PartyAdapter(
  archive: archive,
  restore: restore,
  creditType: creditType,
  credits: credits,
  setCreditLimit: setLimit,
  spec: partyDatasetSpec(id: id, label: id, description: id),
  settings: h.settings,
  load: load,
  create: (draft) async {
    final r = await create(draft);
    return r.isSuccess
        ? Result.success(r.valueOrNull!.id)
        : Result.failure(r.failureOrNull!);
  },
  update: (pid, draft) async {
    final r = await update(pid, draft);
    return r.isSuccess
        ? const Result.success(null)
        : Result.failure(r.failureOrNull!);
  },
);

PartyAdapter _supplierParty(
  DriftSupplierRepository suppliers,
  SequentialIds ids,
  FakeClock clock,
  DataHarness h,
  DriftCreditRepository credits,
  SetCreditLimit setLimit,
) {
  final create = CreateSupplier(
    repository: suppliers,
    settings: h.settings,
    ids: ids,
    clock: clock,
  );
  final update = UpdateSupplier(
    repository: suppliers,
    settings: h.settings,
    clock: clock,
  );
  return PartyAdapter(
    archive: (id) => ArchiveSupplier(repository: suppliers, clock: clock)(id),
    restore: (id) => RestoreSupplier(repository: suppliers, clock: clock)(id),
    creditType: PartyType.supplier,
    credits: credits,
    setCreditLimit: setLimit,
    spec: partyDatasetSpec(
      id: 'suppliers',
      label: 'Suppliers',
      description: 's',
    ),
    settings: h.settings,
    load: () async {
      final r = await suppliers.search(includeArchived: true);
      return Result.success([
        for (final s in r.valueOrNull!)
          PartyView(
            id: s.id,
            name: s.name,
            phone: s.phone,
            email: s.email,
            address: s.address,
            city: s.city,
            state: s.state,
            postalCode: s.postalCode,
            taxId: s.taxId,
            notes: s.notes,
            openingBalance: s.openingBalance,
            updatedAt: s.updatedAt,
            archived: s.isArchived,
          ),
      ]);
    },
    create: (draft) async {
      final r = await create(draft);
      return r.isSuccess
          ? Result.success(r.valueOrNull!.id)
          : Result.failure(r.failureOrNull!);
    },
    update: (pid, draft) async {
      final r = await update(pid, draft);
      return r.isSuccess
          ? const Result.success(null)
          : Result.failure(r.failureOrNull!);
    },
  );
}
