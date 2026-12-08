import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:inventrix/core/database/drift_transaction_runner.dart';
import 'package:inventrix/features/audit/data/repositories/audit_event_log_repository.dart';
import 'package:inventrix/features/audit/data/repositories/drift_audit_event_repository.dart';
import 'package:inventrix/features/audit/data/services/settings_audit_actor_provider.dart';
import 'package:inventrix/features/audit/domain/services/audit_recorder.dart';
import 'package:inventrix/features/data_exchange/data/adapters/tax_adapters.dart';
import 'package:inventrix/features/data_exchange/data/repositories/drift_data_exchange_history_repository.dart';
import 'package:inventrix/features/data_exchange/data/services/archive_spreadsheet_codec.dart';
import 'package:inventrix/features/data_exchange/domain/entities/export_models.dart';
import 'package:inventrix/features/data_exchange/domain/entities/import_models.dart';
import 'package:inventrix/features/data_exchange/domain/services/dataset_registry.dart';
import 'package:inventrix/features/data_exchange/domain/services/header_matcher.dart';
import 'package:inventrix/features/data_exchange/domain/usecases/commit_import.dart';
import 'package:inventrix/features/data_exchange/domain/usecases/export_data.dart';
import 'package:inventrix/features/data_exchange/domain/usecases/load_import_file.dart';
import 'package:inventrix/features/data_exchange/domain/usecases/plan_import.dart';
import 'package:inventrix/features/taxation/data/repositories/drift_tax_config_repository.dart';
import 'package:inventrix/features/taxation/data/repositories/drift_tax_repository.dart';
import 'package:inventrix/features/taxation/domain/entities/tax_calculation.dart';
import 'package:inventrix/features/taxation/domain/entities/tax_config.dart';
import 'package:inventrix/features/taxation/domain/entities/tax_types.dart';
import 'package:inventrix/features/taxation/domain/services/tax_calculator.dart';
import 'package:inventrix/features/taxation/domain/usecases/tax_config_editor.dart';
import 'package:inventrix/shared/data/drift_audit_log_repository.dart';
import 'package:inventrix/shared/domain/value_objects/money.dart';
import 'package:inventrix/shared/domain/value_objects/quantity.dart';

import '../features/audit/audit_test_support.dart';
import 'data_test_support.dart';

Uint8List bytes(String text) => Uint8List.fromList(utf8.encode(text));

Money inr(int minor) =>
    Money.fromMinor(minor, currencyCode: 'INR', decimalPlaces: 2);

/// Tax categories, rules and components through the Import & Export Center,
/// on the real schema: the tax editor validates and audits every write, and
/// the tax calculator reads the imported configuration.
void main() {
  late DataHarness h;
  late TaxConfigEditor editor;
  late DriftTaxRepository read;
  late DatasetRegistry registry;
  late PlanImport planner;
  late CommitImport committer;
  late ExportData exporter;
  late LoadImportFile loader;
  late DriftDataExchangeHistoryRepository history;
  const codec = ArchiveSpreadsheetCodec();

  Future<ImportPlan> planOf(
    String dataset,
    String csv, {
    ImportMode mode = ImportMode.addAndUpdate,
  }) async {
    final table = loader('x.csv', bytes(csv)).valueOrNull!.sheets.single;
    return (await planner(
      datasetId: dataset,
      table: table,
      mapping: HeaderMatcher.autoMap(
        registry.byId(dataset)!.spec,
        table.headers,
      ),
      mode: mode,
    )).valueOrNull!;
  }

  Future<dynamic> commit(ImportPlan p) => committer(
    plan: p,
    selectedRows: {
      for (final r in p.rows)
        if (r.committable) r.rowNumber,
    },
    fileName: 'x.csv',
    format: 'csv',
  );

  Future<String> exportCsv(String dataset) async {
    final f = (await exporter([
      ExportSelection(datasetId: dataset),
    ], ExportFormat.csv)).valueOrNull!;
    return utf8.decode(Uint8List.fromList(f.bytes));
  }

  const ruleHeader =
      'tax_profile,tax_category,jurisdiction,transaction_type,supply_relation,'
      'calculation_method,effective_from\n';

  setUp(() async {
    h = DataHarness();
    await h.db.initialize();
    final events = DriftAuditEventRepository(h.db);
    final recorder = AuditRecorder(
      repository: events,
      actors: SettingsAuditActorProvider(h.db),
      hasher: hasher,
      clock: StepClock(DateTime.utc(2026, 6)),
      ids: CountingIds(),
    );
    final audit = AuditEventLogRepository(
      recorder: recorder,
      events: events,
      legacy: DriftAuditLogRepository(h.db),
    );
    final tx = DriftTransactionRunner(h.db, ids: CountingIds());
    read = DriftTaxRepository(h.db);
    editor = TaxConfigEditor(
      read: read,
      write: DriftTaxConfigRepository(h.db),
      preferences: DriftTaxPreferencesRepository(h.db),
      transactions: tx,
      audit: audit,
      clock: StepClock(DateTime.utc(2026, 6)),
      ids: CountingIds(),
    );
    final rules = TaxRuleAdapter(
      read: read,
      editor: editor,
      settings: h.settings,
    );
    registry = DatasetRegistry([
      TaxCategoryAdapter(read: read, editor: editor, settings: h.settings),
      rules,
      TaxComponentAdapter(
        read: read,
        editor: editor,
        settings: h.settings,
        rules: rules,
      ),
    ]);
    history = DriftDataExchangeHistoryRepository(h.db);
    final ids = CountingIds();
    final clock = StepClock(DateTime.utc(2026, 6));
    loader = const LoadImportFile(codec: codec);
    planner = PlanImport(registry: registry);
    exporter = ExportData(
      registry: registry,
      codec: codec,
      history: history,
      ids: ids,
      clock: clock,
    );
    committer = CommitImport(
      registry: registry,
      transactions: tx,
      history: history,
      audit: audit,
      ids: ids,
      clock: clock,
    );
    expect(
      (await editor.saveRegime(
        const TaxRegime(
          id: 'r',
          name: 'GST',
          countryCode: 'IN',
          currencyCode: 'INR',
        ),
      )).isSuccess,
      isTrue,
    );
    expect(
      (await editor.saveCategory(
        const TaxCategory(
          id: 'cat0',
          name: 'Standard',
          code: 'STD',
          defaultTaxTreatment: TaxTreatment.standardRated,
        ),
      )).isSuccess,
      isTrue,
    );
    expect(
      (await editor.saveProfile(
        const TaxProfile(
          id: 'prof',
          name: 'Main',
          regimeId: 'r',
          isDefault: true,
          defaultTaxCategoryId: 'cat0',
        ),
      )).isSuccess,
      isTrue,
    );
    expect(
      (await editor.saveJurisdiction(
        const TaxJurisdiction(
          id: 'ka',
          regimeId: 'r',
          countryCode: 'IN',
          regionCode: 'KA',
          jurisdictionType: JurisdictionType.state,
        ),
      )).isSuccess,
      isTrue,
    );
  });
  tearDown(() => h.close());

  group('tax categories', () {
    test('add, update by code, switch off an unused one', () async {
      var p = await planOf(
        'tax_categories',
        'code,name,treatment\nGST5,GST 5%,standard_rated\nEX,Exempt,exempt\n',
      );
      expect(p.creates, 2);
      await commit(p);
      p = await planOf(
        'tax_categories',
        'code,name,status\ngst5,GST five percent,archived\n',
      );
      expect(p.rows.single.action, RowAction.update);
      expect(
        p.rows.single.changes.map((c) => c.field),
        containsAll(['name', 'status']),
      );
      await commit(p);
      final c = (await read.loadConfiguration()).valueOrNull!.categories
          .firstWhere((c) => c.code == 'GST5');
      expect(c.name, 'GST five percent');
      expect(c.isActive, isFalse);
    });

    test('bad treatment, duplicate and missing values are refused', () async {
      final p = await planOf(
        'tax_categories',
        'code,name,treatment\nA1,One,nonsense\nA2,,exempt\nA3,Three,exempt\nA3,Again,exempt\n',
      );
      expect(p.rows[0].issues.first.code, 'invalid_value');
      expect(p.rows[1].issues.first.code, 'required');
      expect(p.rows[2].action, RowAction.create);
      expect(p.rows[3].issues.any((i) => i.code == 'duplicate_row'), isTrue);
    });

    test('a category in use cannot be switched off: the import stops, '
        'nothing is kept', () async {
      var p = await planOf(
        'tax_categories',
        'code,name,treatment\nGST5,GST 5%,standard_rated\n',
      );
      await commit(p);
      p = await planOf(
        'tax_rules',
        '${ruleHeader}Main,GST5,KA,sale,intra,percentage,2026-04-01\n',
      );
      expect((await commit(p)).isSuccess, isTrue);
      final off = await planOf(
        'tax_categories',
        'code,name,status\nGST5,GST 5%,archived\nNEW,New one,exempt\n',
      );
      final r = await commit(off);
      expect(r.isFailure, isTrue);
      final cats = (await read.loadConfiguration()).valueOrNull!.categories;
      expect(cats.any((c) => c.code == 'NEW'), isFalse);
      expect(cats.firstWhere((c) => c.code == 'GST5').isActive, isTrue);
    });
  });

  group('tax rules and components', () {
    Future<void> seedCategory() async => commit(
      await planOf(
        'tax_categories',
        'code,name,treatment\nGST5,GST 5%,standard_rated\n',
      ),
    );

    test('rules resolve profile, tax code and region by name and read dates '
        'written in several ways', () async {
      await seedCategory();
      final p = await planOf(
        'tax_rules',
        '${ruleHeader}Main,GST5,KA,sale,intra,percentage,31/03/2026\n'
            'Main,GST5,KA,purchase,intra,percentage,46112\n',
      );
      expect(p.rows.map((r) => r.action), [RowAction.create, RowAction.create]);
      expect(p.rows.first.values['effective_from'], '2026-03-31');
      expect(p.rows.last.values['effective_from'], '2026-03-31');
      expect(p.rows.first.values['rule_key'], contains('GST5'));
      expect((await commit(p)).isSuccess, isTrue);
      expect((await read.loadConfiguration()).valueOrNull!.rules, hasLength(2));
    });

    test('unknown references and bad values are explained', () async {
      await seedCategory();
      final p = await planOf(
        'tax_rules',
        '${ruleHeader}Nope,GST5,KA,sale,intra,percentage,2026-04-01\n'
            'Main,ZZZ,KA,sale,intra,percentage,2026-04-01\n'
            'Main,GST5,XX,sale,intra,percentage,2026-04-01\n'
            'Main,GST5,KA,barter,intra,percentage,2026-04-01\n'
            'Main,GST5,KA,sale,sideways,percentage,2026-04-01\n'
            'Main,GST5,KA,sale,intra,percentage,not a date\n',
      );
      expect(p.rows.map((r) => r.action), everyElement(RowAction.invalid));
      expect(p.rows.map((r) => r.issues.first.code), [
        'unknown_tax_profile',
        'unknown_tax_category',
        'unknown_jurisdiction',
        'invalid_value',
        'invalid_value',
        'invalid_date',
      ]);
    });

    test(
      'components are imported by rule key and the tax engine uses them',
      () async {
        await seedCategory();
        await commit(
          await planOf(
            'tax_rules',
            '${ruleHeader}Main,GST5,KA,sale,intra,percentage,2026-01-01\n',
          ),
        );
        final key = (await read.loadConfiguration()).valueOrNull!.rules
            .map((r) => r.id)
            .single;
        expect(key, isNotEmpty);
        final ruleKey = RegExp(r'Main\|GST5[^,\r\n]*')
            .firstMatch(await exportCsv('tax_rules'))!
            .group(0)!;
        final p = await planOf(
          'tax_components',
          'rule_key,name,component_type,rate_percent,calculation_order\n'
              '"$ruleKey",CGST,cgst,2.5,1\n'
              '"$ruleKey",SGST,sgst,2.5,2\n',
        );
        expect(
          p.creates,
          2,
          reason: p.allIssues.map((i) => i.message).join('; '),
        );
        expect((await commit(p)).isSuccess, isTrue);
        final config = (await read.loadConfiguration()).valueOrNull!;
        expect(config.components.map((c) => c.rateBasisPoints), [250, 250]);
        final result = const TaxCalculator()
            .calculate(
              config,
              TaxCalculationInput(
                taxProfileId: 'prof',
                taxCategoryId: config.categories
                    .firstWhere((c) => c.code == 'GST5')
                    .id,
                transactionType: TaxTransactionType.sale,
                transactionDate: DateTime.utc(2026, 6),
                pricingMode: PricingMode.exclusive,
                sellerLocation: const TaxLocation(
                  countryCode: 'IN',
                  regionCode: 'KA',
                ),
                placeOfSupply: const TaxLocation(
                  countryCode: 'IN',
                  regionCode: 'KA',
                ),
                grossAmount: inr(10000),
                quantity: Quantity.fromUnits(1),
              ),
            )
            .valueOrNull!;
        expect(result.taxCharged, inr(500)); // 2.5% + 2.5%
      },
    );

    test('rates: more than two decimals, a missing rule and an export round '
        'trip', () async {
      await seedCategory();
      await commit(
        await planOf(
          'tax_rules',
          '${ruleHeader}Main,GST5,KA,sale,intra,percentage,2026-01-01\n',
        ),
      );
      final ruleKey = RegExp(r'Main\|GST5[^,\r\n]*')
          .firstMatch(await exportCsv('tax_rules'))!
          .group(0)!;
      final bad = await planOf(
        'tax_components',
        'rule_key,name,component_type,rate_percent\n'
            '"$ruleKey",CGST,cgst,2.555\n'
            'unknown|rule,CGST,cgst,2.5\n',
      );
      expect(bad.rows[0].issues.first.field, 'rate_percent');
      expect(bad.rows[1].issues.first.code, 'unknown_rule');
      await commit(
        await planOf(
          'tax_components',
          'rule_key,name,component_type,rate_percent,calculation_order\n"$ruleKey",CGST,cgst,9,1\n',
        ),
      );
      final csv = await exportCsv('tax_components');
      expect(csv, contains(',9,'));
      final again = await planOf('tax_components', csv);
      expect(again.rows.single.action, RowAction.unchanged);
      final changed = await planOf(
        'tax_components',
        csv.replaceFirst(',9,', ',6,'),
      );
      expect(changed.rows.single.action, RowAction.update);
      expect(changed.rows.single.changes.single.field, 'rate_percent');
    });

    test('the rules export round-trips unchanged', () async {
      await seedCategory();
      await commit(
        await planOf(
          'tax_rules',
          '${ruleHeader}Main,GST5,KA,sale,intra,percentage,2026-01-01\n',
        ),
      );
      final p = await planOf('tax_rules', await exportCsv('tax_rules'));
      expect(p.rows.single.action, RowAction.unchanged);
    });
  });
}
