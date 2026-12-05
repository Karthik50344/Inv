import 'package:inventrix/core/result/result.dart';
import 'package:inventrix/features/data_exchange/data/adapters/adapter_support.dart';
import 'package:inventrix/features/data_exchange/domain/entities/data_record.dart';
import 'package:inventrix/features/data_exchange/domain/entities/dataset_spec.dart';
import 'package:inventrix/features/data_exchange/domain/entities/import_models.dart';
import 'package:inventrix/features/data_exchange/domain/services/dataset_adapter.dart';
import 'package:inventrix/features/data_exchange/domain/services/date_text.dart';
import 'package:inventrix/features/settings/domain/repositories/settings_repository.dart';
import 'package:inventrix/features/taxation/domain/entities/tax_config.dart';
import 'package:inventrix/features/taxation/domain/entities/tax_configuration.dart';
import 'package:inventrix/features/taxation/domain/entities/tax_preferences.dart';
import 'package:inventrix/features/taxation/domain/entities/tax_types.dart';
import 'package:inventrix/features/taxation/domain/repositories/tax_repository.dart';
import 'package:inventrix/features/taxation/domain/services/tax_config_validator.dart';
import 'package:inventrix/features/taxation/domain/usecases/tax_config_editor.dart';

/// Shared parts of the tax datasets: they read the whole configuration,
/// validate with `TaxConfigValidator` and write through `TaxConfigEditor`
/// (same validation, audit and "cannot switch off while in use" rules as the
/// tax settings screens). Nothing here touches the tax engine, and posted
/// invoices keep their own tax snapshot, so a change only affects documents
/// made after it.
abstract class _TaxAdapter implements DatasetAdapter {
  _TaxAdapter(this.read, this.editor, this.settings);

  /// Reads the configuration.
  final TaxRepository read;

  /// Saves changes.
  final TaxConfigEditor editor;

  /// Currency (for fixed amounts).
  final SettingsRepository settings;

  /// The configuration read by the last [records].
  late TaxConfiguration config;

  /// Currency code and decimals of fixed amounts.
  int decimals = 2;
  String? _currency;

  @override
  String? get currencyCode => _currency;

  /// Version token of a record: changes whenever one of its values changes.
  String versionOf(Map<String, String> values) =>
      values.entries.map((e) => '${e.key}=${e.value}').join('|').hashCode
          .toString();

  /// Loads the configuration; call at the start of [records].
  Future<Result<TaxConfiguration>> load() async {
    final cur = await settings.getCurrencyConfig();
    final c = cur.valueOrNull;
    if (c == null) {
      return Result.failure(cur.failureOrNull!);
    }
    _currency = c.currencyCode;
    decimals = c.decimalPlaces;
    final loaded = await read.loadConfiguration();
    final value = loaded.valueOrNull;
    if (value == null) {
      return Result.failure(loaded.failureOrNull!);
    }
    config = value;
    return Result.success(value);
  }

  /// `yes` / `no` helper for flags.
  String yn(bool v) => v ? 'yes' : 'no';

  @override
  String? possibleDuplicate(Map<String, String> values, {String? excludeId}) =>
      null;

  /// Switches a record on or off after saving it.
  Future<Result<void>> applyActive(
    TaxConfigKind kind,
    String id,
    bool wasActive,
    String status,
  ) async {
    final want = status != 'archived';
    if (want == wasActive) {
      return const Result.success(null);
    }
    return editor.setActive(kind, id, active: want);
  }

  /// Basis points of a percent text such as `2.5`; `null` when invalid.
  static int? basisPoints(String text) {
    final t = text.trim();
    if (!RegExp(r'^\d{1,3}(\.\d{1,2})?$').hasMatch(t)) {
      return null;
    }
    final parts = t.split('.');
    final frac = parts.length > 1 ? parts[1].padRight(2, '0') : '00';
    final bp = int.parse(parts[0]) * 100 + int.parse(frac);
    return bp > 100000 ? null : bp;
  }

  /// A percent text of [bp]: `1800` -> `18`, `250` -> `2.5`.
  static String percent(int bp) {
    final whole = bp ~/ 100;
    final frac = bp % 100;
    if (frac == 0) {
      return '$whole';
    }
    final f = frac.toString().padLeft(2, '0').replaceFirst(RegExp(r'0$'), '');
    return '$whole.$f';
  }
}

RowIssue _issue(String field, String code, String message, {String? hint}) =>
    RowIssue(
      row: 0,
      field: field,
      code: code,
      message: message,
      suggestion: hint,
    );

List<RowIssue> _fromMap(
  Map<String, String> errors,
  Map<String, String> fields,
) => [
  for (final e in errors.entries)
    _issue(fields[e.key] ?? e.key, 'invalid_value', e.value),
];

// ------------------------------------------------------------------------
// Tax categories
// ------------------------------------------------------------------------

/// Tax categories (the "tax codes" such as GST5). Business key: the code.
final class TaxCategoryAdapter extends _TaxAdapter {
  /// Creates the adapter.
  TaxCategoryAdapter({
    required TaxRepository read,
    required TaxConfigEditor editor,
    required SettingsRepository settings,
  }) : super(read, editor, settings);

  /// The file contract.
  static const DatasetSpec datasetSpec = DatasetSpec(
    id: 'tax_categories',
    label: 'Tax categories (tax codes)',
    description: 'Tax codes such as GST5 with their default treatment.',
    titleField: 'name',
    matchKeyFields: ['code'],
    fields: [
      FieldSpec(key: 'id', label: 'ID', kind: FieldKind.text, technical: true),
      FieldSpec(
        key: 'code',
        label: 'Tax code',
        kind: FieldKind.text,
        required: true,
        example: 'GST5',
        help: 'Unique code.',
      ),
      FieldSpec(
        key: 'name',
        label: 'Tax name',
        kind: FieldKind.text,
        required: true,
        example: 'GST 5%',
      ),
      FieldSpec(
        key: 'treatment',
        label: 'Tax type',
        kind: FieldKind.text,
        required: true,
        aliases: ['tax type', 'default treatment'],
        example: 'standard_rated',
        help: 'standard_rated, reduced_rated, zero_rated, exempt, '
            'out_of_scope or reverse_charge.',
      ),
      FieldSpec(
        key: 'description',
        label: 'Description',
        kind: FieldKind.text,
        clearable: true,
      ),
      FieldSpec(
        key: 'status',
        label: 'Status',
        kind: FieldKind.text,
        example: 'active',
        help: 'active or archived (switched off). A category in use cannot '
            'be switched off.',
      ),
    ],
  );

  @override
  DatasetSpec get spec => datasetSpec;

  Map<String, String> _values(TaxCategory c) => {
    'code': c.code,
    'name': c.name,
    'treatment': c.defaultTaxTreatment.code,
    'description': c.description ?? '',
    'status': c.isActive ? 'active' : 'archived',
  };

  @override
  Future<Result<List<DataRecord>>> records() async {
    final loaded = await load();
    final c = loaded.valueOrNull;
    if (c == null) {
      return Result.failure(loaded.failureOrNull!);
    }
    return Result.success([
      for (final cat in c.categories)
        DataRecord(
          id: cat.id,
          values: _values(cat),
          version: versionOf(_values(cat)),
          archived: !cat.isActive,
        ),
    ]);
  }

  TaxCategory? _build(Map<String, String> v, String id, List<RowIssue> issues) {
    final treatment = TaxTreatment.tryParse((v['treatment'] ?? '').trim());
    if (treatment == null) {
      issues.add(
        _issue(
          'treatment',
          'invalid_value',
          '"${v['treatment']}" is not a tax type.',
          hint: 'Use standard_rated, reduced_rated, zero_rated, exempt, '
              'out_of_scope or reverse_charge.',
        ),
      );
      return null;
    }
    final description = (v['description'] ?? '').trim();
    return TaxCategory(
      id: id,
      name: (v['name'] ?? '').trim(),
      code: (v['code'] ?? '').trim().toUpperCase(),
      defaultTaxTreatment: treatment,
      description: description.isEmpty ? null : description,
    );
  }

  @override
  Future<RowCheck> check(
    Map<String, String> values,
    DataRecord? existing,
  ) async {
    final issues = <RowIssue>[];
    final status = canonicalStatus(
      values['status'] ?? '',
      fallback: existing?.values['status'] ?? 'active',
    );
    if (status == null) {
      issues.add(invalidStatusIssue);
    }
    final cat = _build(values, existing?.id ?? 'new', issues);
    if (cat != null) {
      issues.addAll(
        _fromMap(TaxConfigValidator.category(cat, config), const {}),
      );
    }
    return RowCheck(
      issues: issues,
      canonical: cat == null
          ? values
          : {..._values(cat), 'status': status ?? 'active'},
    );
  }

  @override
  Map<String, String> uniqueKeys(Map<String, String> values) {
    final code = (values['code'] ?? '').trim().toUpperCase();
    return code.isEmpty ? const {} : {'code': code};
  }

  @override
  Future<Result<String>> create(Map<String, String> values) async {
    final cat = _build(values, editor.newId(), []);
    final saved = await editor.saveCategory(cat!);
    final id = saved.valueOrNull;
    if (id == null) {
      return saved;
    }
    final done = await applyActive(
      TaxConfigKind.category,
      id,
      true,
      values['status'] ?? 'active',
    );
    return done.isFailure ? Result.failure(done.failureOrNull!) : Result.success(id);
  }

  @override
  Future<Result<void>> update(String id, Map<String, String> values) async {
    final before = config.category(id);
    final saved = await editor.saveCategory(
      _build(values, id, [])!.copyWithActive(before?.isActive ?? true),
    );
    if (saved.isFailure) {
      return Result.failure(saved.failureOrNull!);
    }
    return applyActive(
      TaxConfigKind.category,
      id,
      before?.isActive ?? true,
      values['status'] ?? 'active',
    );
  }
}

extension on TaxCategory {
  TaxCategory copyWithActive(bool active) => TaxCategory(
    id: id,
    name: name,
    code: code,
    defaultTaxTreatment: defaultTaxTreatment,
    description: description,
    isActive: active,
  );
}

// ------------------------------------------------------------------------
// Tax rules
// ------------------------------------------------------------------------

/// Tax rules: which category applies for a profile, place, transaction type
/// and dates. They refer to the profile by name, the category by tax code
/// and the jurisdiction by region code. The read-only `rule_key` column is
/// what the components dataset uses to point at a rule.
final class TaxRuleAdapter extends _TaxAdapter {
  /// Creates the adapter.
  TaxRuleAdapter({
    required TaxRepository read,
    required TaxConfigEditor editor,
    required SettingsRepository settings,
  }) : super(read, editor, settings);

  /// The file contract.
  static const DatasetSpec datasetSpec = DatasetSpec(
    id: 'tax_rules',
    label: 'Tax rules',
    description: 'When a tax code applies: profile, place, type, dates.',
    titleField: 'rule_key',
    matchKeyFields: [
      'tax_profile',
      'tax_category',
      'jurisdiction',
      'transaction_type',
      'customer_tax_status',
      'supply_type',
      'supply_relation',
      'effective_from',
    ],
    dependsOn: ['tax_categories'],
    fields: [
      FieldSpec(key: 'id', label: 'ID', kind: FieldKind.text, technical: true),
      FieldSpec(
        key: 'rule_key',
        label: 'Rule key',
        kind: FieldKind.text,
        importable: false,
        help: 'Reference only. Components point at a rule with this key.',
      ),
      FieldSpec(
        key: 'tax_profile',
        label: 'Tax profile',
        kind: FieldKind.reference,
        required: true,
        example: 'India GST',
        help: 'The NAME of an existing tax profile.',
      ),
      FieldSpec(
        key: 'tax_category',
        label: 'Tax code',
        kind: FieldKind.reference,
        required: true,
        aliases: ['tax category'],
        example: 'GST5',
        help: 'The CODE of an existing tax category.',
      ),
      FieldSpec(
        key: 'jurisdiction',
        label: 'Region code',
        kind: FieldKind.reference,
        clearable: true,
        aliases: ['region'],
        example: 'TN',
        help: 'Region code of a jurisdiction of the profile\'s regime. '
            'Empty / [clear] = everywhere.',
      ),
      FieldSpec(
        key: 'transaction_type',
        label: 'Applies to',
        kind: FieldKind.text,
        clearable: true,
        aliases: ['transaction type', 'applicable transaction types'],
        example: 'sale',
        help: 'sale, purchase, sales_return or purchase_return. Empty / '
            '[clear] = all.',
      ),
      FieldSpec(
        key: 'customer_tax_status',
        label: 'Customer tax status',
        kind: FieldKind.text,
        clearable: true,
        example: 'registered',
      ),
      FieldSpec(
        key: 'supply_type',
        label: 'Supply type',
        kind: FieldKind.text,
        clearable: true,
      ),
      FieldSpec(
        key: 'supply_relation',
        label: 'Intra / inter state',
        kind: FieldKind.text,
        aliases: ['supply relation'],
        example: 'intra',
        help: 'any, intra (same state), inter (other state) or cross_border.',
      ),
      FieldSpec(
        key: 'calculation_method',
        label: 'Calculation',
        kind: FieldKind.text,
        required: true,
        example: 'percentage',
        help: 'percentage or fixed.',
      ),
      FieldSpec(
        key: 'stackable',
        label: 'Stackable',
        kind: FieldKind.boolean,
        example: 'no',
      ),
      FieldSpec(
        key: 'effective_from',
        label: 'Effective from',
        kind: FieldKind.date,
        required: true,
        example: '2026-04-01',
        help: 'yyyy-mm-dd (31/03/2026 and Excel dates also work).',
      ),
      FieldSpec(
        key: 'effective_until',
        label: 'Effective until',
        kind: FieldKind.date,
        clearable: true,
        example: '2027-03-31',
      ),
      FieldSpec(
        key: 'priority',
        label: 'Priority',
        kind: FieldKind.integer,
        example: '0',
      ),
      FieldSpec(
        key: 'status',
        label: 'Status',
        kind: FieldKind.text,
        example: 'active',
        help: 'active or archived (switched off).',
      ),
    ],
  );

  @override
  DatasetSpec get spec => datasetSpec;

  String _profileName(String id) => config.profile(id)?.name ?? '';
  String _categoryCode(String id) => config.category(id)?.code ?? '';
  String _region(String? id) =>
      id == null ? '' : (config.jurisdiction(id)?.regionCode ?? '');

  /// The readable key of a rule's identifying values.
  static String keyOf(Map<String, String> v) => [
    v['tax_profile'] ?? '',
    (v['tax_category'] ?? '').toUpperCase(),
    (v['jurisdiction'] ?? '').toUpperCase(),
    v['transaction_type'] ?? '',
    v['customer_tax_status'] ?? '',
    v['supply_type'] ?? '',
    v['supply_relation'] ?? 'any',
    v['effective_from'] ?? '',
  ].join('|');

  Map<String, String> _values(TaxRule r) {
    final v = {
      'tax_profile': _profileName(r.taxProfileId),
      'tax_category': _categoryCode(r.taxCategoryId),
      'jurisdiction': _region(r.jurisdictionId),
      'transaction_type': r.transactionType?.code ?? '',
      'customer_tax_status': r.customerTaxStatus ?? '',
      'supply_type': r.supplyType ?? '',
      'supply_relation': r.supplyRelation.code,
      'calculation_method': r.calculationMethod.code,
      'stackable': yn(r.isStackable),
      'effective_from': DateText.format(r.effectiveFrom),
      'effective_until':
          r.effectiveUntil == null ? '' : DateText.format(r.effectiveUntil!),
      'priority': '${r.priority}',
      'status': r.isActive ? 'active' : 'archived',
    };
    return {'rule_key': keyOf(v), ...v};
  }

  @override
  Future<Result<List<DataRecord>>> records() async {
    final loaded = await load();
    final c = loaded.valueOrNull;
    if (c == null) {
      return Result.failure(loaded.failureOrNull!);
    }
    return Result.success([
      for (final r in c.rules)
        DataRecord(
          id: r.id,
          values: _values(r),
          version: versionOf(_values(r)),
          archived: !r.isActive,
        ),
    ]);
  }

  TaxRule? _build(
    Map<String, String> v,
    String id,
    List<RowIssue> issues, {
    bool active = true,
  }) {
    final profile = config.profiles
        .where((p) => keyOf2(p.name) == keyOf2(v['tax_profile'] ?? ''))
        .firstOrNull;
    if (profile == null) {
      issues.add(
        _issue(
          'tax_profile',
          'unknown_tax_profile',
          'No tax profile named "${v['tax_profile']}".',
          hint: 'Create the profile in Tax settings first.',
        ),
      );
    }
    final category = config.categories
        .where(
          (c) => c.code.toUpperCase() == (v['tax_category'] ?? '').trim().toUpperCase(),
        )
        .firstOrNull;
    if (category == null) {
      issues.add(
        _issue(
          'tax_category',
          'unknown_tax_category',
          'No tax code "${v['tax_category']}".',
          hint: 'Import the tax categories first.',
        ),
      );
    }
    String? jurisdictionId;
    final region = (v['jurisdiction'] ?? '').trim();
    if (region.isNotEmpty && profile != null) {
      final j = config.jurisdictions
          .where(
            (j) =>
                j.regimeId == profile.regimeId &&
                (j.regionCode ?? '').toUpperCase() == region.toUpperCase(),
          )
          .firstOrNull;
      if (j == null) {
        issues.add(
          _issue(
            'jurisdiction',
            'unknown_jurisdiction',
            'No region "$region" in the regime of this profile.',
          ),
        );
      } else {
        jurisdictionId = j.id;
      }
    }
    TaxTransactionType? type;
    final typeText = (v['transaction_type'] ?? '').trim();
    if (typeText.isNotEmpty) {
      type = TaxTransactionType.tryParse(typeText);
      if (type == null) {
        issues.add(
          _issue('transaction_type', 'invalid_value', '"$typeText" is not sale, purchase, sales_return or purchase_return.'),
        );
      }
    }
    final method = TaxCalculationMethod.tryParse(
      (v['calculation_method'] ?? '').trim(),
    );
    if (method == null) {
      issues.add(
        _issue('calculation_method', 'invalid_value', 'Calculation must be percentage or fixed.'),
      );
    }
    final relationText = (v['supply_relation'] ?? '').trim();
    final relation = relationText.isEmpty
        ? SupplyRelation.any
        : SupplyRelation.values
              .where((r) => r.code == relationText.toLowerCase())
              .firstOrNull;
    if (relation == null) {
      issues.add(
        _issue('supply_relation', 'invalid_value', '"$relationText" is not any, intra, inter or cross_border.'),
      );
    }
    final fromText = DateText.normalize(v['effective_from'] ?? '');
    if (fromText == null) {
      issues.add(
        _issue('effective_from', 'invalid_date', '"${v['effective_from']}" is not a date.', hint: 'Use yyyy-mm-dd.'),
      );
    }
    final untilRaw = (v['effective_until'] ?? '').trim();
    final untilText = untilRaw.isEmpty ? null : DateText.normalize(untilRaw);
    if (untilRaw.isNotEmpty && untilText == null) {
      issues.add(
        _issue('effective_until', 'invalid_date', '"$untilRaw" is not a date.', hint: 'Use yyyy-mm-dd.'),
      );
    }
    final priority = int.tryParse((v['priority'] ?? '').trim().isEmpty ? '0' : v['priority']!.trim());
    if (priority == null) {
      issues.add(_issue('priority', 'invalid_value', 'Priority must be a whole number.'));
    }
    final stackableText = (v['stackable'] ?? '').trim();
    final stackable = stackableText.isEmpty ? false : parseYesNo(stackableText);
    if (stackable == null) {
      issues.add(_issue('stackable', 'invalid_boolean', '"$stackableText" is not yes or no.'));
    }
    if (profile == null ||
        category == null ||
        method == null ||
        relation == null ||
        fromText == null ||
        priority == null ||
        stackable == null ||
        (untilRaw.isNotEmpty && untilText == null) ||
        (typeText.isNotEmpty && type == null) ||
        issues.isNotEmpty) {
      return null;
    }
    return TaxRule(
      id: id,
      taxProfileId: profile.id,
      taxCategoryId: category.id,
      jurisdictionId: jurisdictionId,
      transactionType: type,
      customerTaxStatus: (v['customer_tax_status'] ?? '').trim().isEmpty
          ? null
          : v['customer_tax_status']!.trim(),
      supplyType: (v['supply_type'] ?? '').trim().isEmpty
          ? null
          : v['supply_type']!.trim(),
      supplyRelation: relation,
      calculationMethod: method,
      isStackable: stackable,
      effectiveFrom: DateText.parse(fromText),
      effectiveUntil: untilText == null ? null : DateText.parse(untilText),
      priority: priority,
      isActive: active,
    );
  }

  static String keyOf2(String s) => s.trim().toLowerCase();

  @override
  Future<RowCheck> check(
    Map<String, String> values,
    DataRecord? existing,
  ) async {
    final issues = <RowIssue>[];
    final status = canonicalStatus(
      values['status'] ?? '',
      fallback: existing?.values['status'] ?? 'active',
    );
    if (status == null) {
      issues.add(invalidStatusIssue);
    }
    final rule = _build(values, existing?.id ?? 'new', issues);
    if (rule != null) {
      issues.addAll(
        _fromMap(TaxConfigValidator.rule(rule, config), const {
          'taxProfileId': 'tax_profile',
          'taxCategoryId': 'tax_category',
          'jurisdictionId': 'jurisdiction',
          'effectiveFrom': 'effective_from',
          'effectiveUntil': 'effective_until',
        }),
      );
    }
    if (rule == null) {
      return RowCheck(issues: issues, canonical: values);
    }
    final canon = _values(rule);
    return RowCheck(
      issues: issues,
      canonical: {...canon, 'status': status ?? 'active'},
    );
  }

  @override
  Map<String, String> uniqueKeys(Map<String, String> values) {
    final from = DateText.normalize(values['effective_from'] ?? '');
    if ((values['tax_profile'] ?? '').trim().isEmpty ||
        (values['tax_category'] ?? '').trim().isEmpty ||
        from == null) {
      return const {};
    }
    String low(String key) => (values[key] ?? '').trim().toLowerCase();
    return {
      'rule': keyOf({
        'tax_profile': low('tax_profile'),
        'tax_category': low('tax_category'),
        'jurisdiction': low('jurisdiction'),
        'transaction_type': low('transaction_type'),
        'customer_tax_status': low('customer_tax_status'),
        'supply_type': low('supply_type'),
        'supply_relation': low('supply_relation').isEmpty
            ? 'any'
            : low('supply_relation'),
        'effective_from': from,
      }).toLowerCase(),
    };
  }

  @override
  Future<Result<String>> create(Map<String, String> values) async {
    final rule = _build(values, editor.newId(), []);
    final saved = await editor.saveRule(rule!);
    final id = saved.valueOrNull;
    if (id == null) {
      return saved;
    }
    final done = await applyActive(
      TaxConfigKind.rule,
      id,
      true,
      values['status'] ?? 'active',
    );
    return done.isFailure ? Result.failure(done.failureOrNull!) : Result.success(id);
  }

  @override
  Future<Result<void>> update(String id, Map<String, String> values) async {
    final before = config.rules.where((r) => r.id == id).firstOrNull;
    final saved = await editor.saveRule(
      _build(values, id, [], active: before?.isActive ?? true)!,
    );
    if (saved.isFailure) {
      return Result.failure(saved.failureOrNull!);
    }
    return applyActive(
      TaxConfigKind.rule,
      id,
      before?.isActive ?? true,
      values['status'] ?? 'active',
    );
  }
}

// ------------------------------------------------------------------------
// Tax components
// ------------------------------------------------------------------------

/// The components of a rule (CGST, SGST, IGST, cess...) with their rates.
/// A component belongs to a rule, referred to by the rule key of the rules
/// export. Business key: rule key + component name.
final class TaxComponentAdapter extends _TaxAdapter {
  /// Creates the adapter.
  TaxComponentAdapter({
    required TaxRepository read,
    required TaxConfigEditor editor,
    required SettingsRepository settings,
    required TaxRuleAdapter rules,
  }) : _rules = rules,
       super(read, editor, settings);

  final TaxRuleAdapter _rules;
  Map<String, TaxRule> _ruleByKey = {};

  /// The file contract.
  static const DatasetSpec datasetSpec = DatasetSpec(
    id: 'tax_components',
    label: 'Tax components and rates',
    description: 'CGST, SGST, IGST, cess... with their percentages.',
    titleField: 'name',
    matchKeyFields: ['rule_key', 'name'],
    dependsOn: ['tax_rules'],
    fields: [
      FieldSpec(key: 'id', label: 'ID', kind: FieldKind.text, technical: true),
      FieldSpec(
        key: 'rule_key',
        label: 'Rule key',
        kind: FieldKind.reference,
        required: true,
        example: 'India GST|GST5|TN|sale||| intra|2026-04-01',
        help: 'The rule key from the tax rules export (import rules first).',
      ),
      FieldSpec(
        key: 'name',
        label: 'Component name',
        kind: FieldKind.text,
        required: true,
        example: 'CGST',
      ),
      FieldSpec(
        key: 'component_type',
        label: 'Component type',
        kind: FieldKind.text,
        required: true,
        aliases: ['type'],
        example: 'cgst',
        help: 'cgst, sgst, igst, utgst, vat, sales_tax, gst, hst, pst, qst, '
            'cess or custom.',
      ),
      FieldSpec(
        key: 'rate_percent',
        label: 'Rate %',
        kind: FieldKind.decimal,
        aliases: ['rate', 'percentage'],
        example: '2.5',
        help: 'Percent with at most 2 decimals (for percentage rules).',
      ),
      FieldSpec(
        key: 'fixed_amount',
        label: 'Fixed amount',
        kind: FieldKind.money,
        clearable: true,
        example: '10.00',
        help: 'For fixed rules.',
      ),
      FieldSpec(
        key: 'calculation_order',
        label: 'Calculation order',
        kind: FieldKind.integer,
        example: '1',
      ),
      FieldSpec(
        key: 'compound',
        label: 'Compound',
        kind: FieldKind.boolean,
        example: 'no',
      ),
      FieldSpec(
        key: 'recoverable',
        label: 'Recoverable',
        kind: FieldKind.boolean,
        example: 'no',
      ),
      FieldSpec(
        key: 'currency',
        label: 'Currency',
        kind: FieldKind.text,
        importable: false,
        help: 'Reference only: the currency of fixed amounts.',
      ),
      FieldSpec(
        key: 'status',
        label: 'Status',
        kind: FieldKind.text,
        example: 'active',
        help: 'active or archived (switched off).',
      ),
    ],
  );

  @override
  DatasetSpec get spec => datasetSpec;

  String _fixed(int? minor) {
    if (minor == null) {
      return '';
    }
    final neg = minor < 0;
    final abs = minor.abs();
    final d = decimals;
    if (d == 0) {
      return '${neg ? '-' : ''}$abs';
    }
    final s = abs.toString().padLeft(d + 1, '0');
    return '${neg ? '-' : ''}${s.substring(0, s.length - d)}.${s.substring(s.length - d)}';
  }

  Map<String, String> _values(TaxComponent c, String ruleKey) => {
    'rule_key': ruleKey,
    'name': c.name,
    'component_type': c.componentType.code,
    'rate_percent': _TaxAdapter.percent(c.rateBasisPoints),
    'fixed_amount': _fixed(c.fixedAmountMinor),
    'calculation_order': '${c.calculationOrder}',
    'compound': yn(c.isCompound),
    'recoverable': yn(c.isRecoverable),
    'currency': currencyCode ?? '',
    'status': c.isActive ? 'active' : 'archived',
  };

  @override
  Future<Result<List<DataRecord>>> records() async {
    final loaded = await load();
    final c = loaded.valueOrNull;
    if (c == null) {
      return Result.failure(loaded.failureOrNull!);
    }
    // The rule keys come from the rule adapter so both files agree.
    final rulesRead = await _rules.records();
    if (rulesRead.isFailure) {
      return Result.failure(rulesRead.failureOrNull!);
    }
    _ruleByKey = {};
    final keyById = <String, String>{};
    for (final r in c.rules) {
      final key = _rules._values(r)['rule_key']!;
      _ruleByKey[key.toLowerCase()] = r;
      keyById[r.id] = key;
    }
    return Result.success([
      for (final comp in c.components)
        if (keyById[comp.taxRuleId] != null)
          DataRecord(
            id: comp.id,
            values: _values(comp, keyById[comp.taxRuleId]!),
            version: versionOf(_values(comp, keyById[comp.taxRuleId]!)),
            archived: !comp.isActive,
          ),
    ]);
  }

  TaxComponent? _build(
    Map<String, String> v,
    String id,
    List<RowIssue> issues, {
    bool active = true,
  }) {
    final rule = _ruleByKey[(v['rule_key'] ?? '').trim().toLowerCase()];
    if (rule == null) {
      issues.add(
        _issue(
          'rule_key',
          'unknown_rule',
          'No tax rule has the key "${v['rule_key']}".',
          hint: 'Import the tax rules first and copy the rule key from the '
              'rules export.',
        ),
      );
    }
    final type = (v['component_type'] ?? '').trim().toLowerCase();
    if (type.isEmpty) {
      issues.add(_issue('component_type', 'required', 'Component type is required.'));
    }
    final rateText = (v['rate_percent'] ?? '').trim();
    final bp = rateText.isEmpty ? 0 : _TaxAdapter.basisPoints(rateText);
    if (bp == null) {
      issues.add(
        _issue('rate_percent', 'invalid_value', '"$rateText" is not a percentage with at most 2 decimals.'),
      );
    }
    int? fixedMinor;
    final fixedText = (v['fixed_amount'] ?? '').trim();
    if (fixedText.isNotEmpty) {
      final m = RegExp(r'^\d+(\.\d+)?$').hasMatch(fixedText) &&
              (fixedText.contains('.')
                  ? fixedText.split('.')[1].length <= decimals
                  : true)
          ? _parseMinor(fixedText)
          : null;
      if (m == null) {
        issues.add(
          _issue('fixed_amount', 'invalid_value', '"$fixedText" is not an amount with at most $decimals decimals.'),
        );
      }
      fixedMinor = m;
    }
    final order = int.tryParse((v['calculation_order'] ?? '').trim().isEmpty ? '1' : v['calculation_order']!.trim());
    if (order == null) {
      issues.add(_issue('calculation_order', 'invalid_value', 'Calculation order must be a whole number.'));
    }
    bool? flag(String key) {
      final t = (v[key] ?? '').trim();
      final p = t.isEmpty ? false : parseYesNo(t);
      if (p == null) {
        issues.add(_issue(key, 'invalid_boolean', '"$t" is not yes or no.'));
      }
      return p;
    }
    final compound = flag('compound');
    final recoverable = flag('recoverable');
    if (issues.isNotEmpty || rule == null || bp == null || order == null) {
      return null;
    }
    return TaxComponent(
      id: id,
      taxRuleId: rule.id,
      name: (v['name'] ?? '').trim(),
      componentType: TaxComponentType(type),
      calculationOrder: order,
      rateBasisPoints: bp,
      fixedAmountMinor: fixedMinor,
      isCompound: compound ?? false,
      isRecoverable: recoverable ?? false,
      isActive: active,
    );
  }

  int? _parseMinor(String text) {
    final parts = text.split('.');
    final frac = (parts.length > 1 ? parts[1] : '').padRight(decimals, '0');
    final whole = int.tryParse(parts[0]);
    final f = decimals == 0 ? 0 : int.tryParse(frac);
    if (whole == null || f == null) {
      return null;
    }
    var scale = 1;
    for (var i = 0; i < decimals; i++) {
      scale *= 10;
    }
    return whole * scale + f;
  }

  @override
  Future<RowCheck> check(
    Map<String, String> values,
    DataRecord? existing,
  ) async {
    final issues = <RowIssue>[];
    final status = canonicalStatus(
      values['status'] ?? '',
      fallback: existing?.values['status'] ?? 'active',
    );
    if (status == null) {
      issues.add(invalidStatusIssue);
    }
    final comp = _build(values, existing?.id ?? 'new', issues);
    if (comp == null) {
      return RowCheck(issues: issues, canonical: values);
    }
    issues.addAll(
      _fromMap(TaxConfigValidator.component(comp, config), const {
        'taxRuleId': 'rule_key',
        'rateBasisPoints': 'rate_percent',
        'fixedAmountMinor': 'fixed_amount',
        'calculationOrder': 'calculation_order',
        'type': 'component_type',
      }),
    );
    final key = (values['rule_key'] ?? '').trim();
    return RowCheck(
      issues: issues,
      canonical: {..._values(comp, key), 'status': status ?? 'active'},
    );
  }

  @override
  Map<String, String> uniqueKeys(Map<String, String> values) {
    final key = (values['rule_key'] ?? '').trim().toLowerCase();
    final name = keyOf(values['name'] ?? '');
    return key.isEmpty || name.isEmpty ? const {} : {'component': '$key|$name'};
  }

  @override
  Future<Result<String>> create(Map<String, String> values) async {
    final comp = _build(values, editor.newId(), []);
    final saved = await editor.saveComponent(comp!);
    final id = saved.valueOrNull;
    if (id == null) {
      return saved;
    }
    final done = await applyActive(
      TaxConfigKind.component,
      id,
      true,
      values['status'] ?? 'active',
    );
    return done.isFailure ? Result.failure(done.failureOrNull!) : Result.success(id);
  }

  @override
  Future<Result<void>> update(String id, Map<String, String> values) async {
    final before = config.components.where((c) => c.id == id).firstOrNull;
    final saved = await editor.saveComponent(
      _build(values, id, [], active: before?.isActive ?? true)!,
    );
    if (saved.isFailure) {
      return Result.failure(saved.failureOrNull!);
    }
    return applyActive(
      TaxConfigKind.component,
      id,
      before?.isActive ?? true,
      values['status'] ?? 'active',
    );
  }
}
