import 'package:inventrix/core/result/result.dart';
import 'package:inventrix/features/categories/domain/entities/category.dart';
import 'package:inventrix/features/categories/domain/repositories/category_repository.dart';
import 'package:inventrix/features/data_exchange/data/adapters/adapter_support.dart';
import 'package:inventrix/features/data_exchange/domain/entities/data_record.dart';
import 'package:inventrix/features/data_exchange/domain/entities/dataset_spec.dart';
import 'package:inventrix/features/data_exchange/domain/entities/import_models.dart';
import 'package:inventrix/features/data_exchange/domain/services/dataset_adapter.dart';
import 'package:inventrix/features/products/domain/entities/product.dart';
import 'package:inventrix/features/products/domain/entities/product_draft.dart';
import 'package:inventrix/features/products/domain/entities/product_filter.dart';
import 'package:inventrix/features/products/domain/entities/unit_of_measure.dart';
import 'package:inventrix/features/products/domain/repositories/product_repository.dart';
import 'package:inventrix/features/products/domain/repositories/unit_repository.dart';
import 'package:inventrix/features/products/domain/services/product_validator.dart';
import 'package:inventrix/features/products/domain/usecases/archive_product.dart';
import 'package:inventrix/features/products/domain/usecases/create_product.dart';
import 'package:inventrix/features/products/domain/usecases/restore_product.dart';
import 'package:inventrix/features/products/domain/usecases/update_product.dart';
import 'package:inventrix/features/settings/domain/entities/tax_rate.dart';
import 'package:inventrix/features/settings/domain/repositories/settings_repository.dart';
import 'package:inventrix/features/settings/domain/repositories/tax_rate_repository.dart';

/// Products. Business key: the SKU (the barcode must also stay unique).
///
/// References are written by name so a file works on another installation:
/// the category by its name, the unit by its symbol and the tax rate by its
/// name. Stock is never part of this dataset, and the tax classification
/// (category / override) of a product is kept as it is.
final class ProductAdapter implements DatasetAdapter {
  /// Creates the adapter.
  ProductAdapter({
    required ProductRepository products,
    required CategoryRepository categories,
    required UnitRepository units,
    required TaxRateRepository taxRates,
    required ProductValidator validator,
    required CreateProduct create,
    required UpdateProduct update,
    required ArchiveProduct archive,
    required RestoreProduct restore,
    required SettingsRepository settings,
  }) : _products = products,
       _categories = categories,
       _units = units,
       _taxRates = taxRates,
       _validator = validator,
       _create = create,
       _update = update,
       _archive = archive,
       _restore = restore,
       _settings = settings;

  final ProductRepository _products;
  final CategoryRepository _categories;
  final UnitRepository _units;
  final TaxRateRepository _taxRates;
  final ProductValidator _validator;
  final CreateProduct _create;
  final UpdateProduct _update;
  final ArchiveProduct _archive;
  final RestoreProduct _restore;
  final SettingsRepository _settings;

  String? _currency;
  Map<String, Product> _byId = {};
  List<Category> _categoryList = const [];
  List<UnitOfMeasure> _unitList = const [];
  List<TaxRate> _taxList = const [];

  /// The file contract.
  static const DatasetSpec datasetSpec = DatasetSpec(
    id: 'products',
    label: 'Products',
    description: 'Items you sell, with prices, category, unit and tax rate.',
    titleField: 'name',
    matchKeyFields: ['sku'],
    dependsOn: ['categories', 'units'],
    fields: [
      FieldSpec(
        key: 'id',
        label: 'ID',
        kind: FieldKind.text,
        technical: true,
        help: 'Internal id. Leave empty for new products.',
      ),
      FieldSpec(
        key: 'sku',
        label: 'SKU',
        kind: FieldKind.text,
        example: 'FR001',
        help: 'Unique code. Empty on a new product gets the next automatic SKU.',
      ),
      FieldSpec(
        key: 'name',
        label: 'Product name',
        kind: FieldKind.text,
        required: true,
        aliases: ['name', 'product'],
        example: 'Apple',
      ),
      FieldSpec(
        key: 'barcode',
        label: 'Barcode',
        kind: FieldKind.text,
        clearable: true,
        example: '8901234567890',
        help: '4-64 letters, numbers or dashes; unique.',
      ),
      FieldSpec(
        key: 'description',
        label: 'Description',
        kind: FieldKind.text,
        clearable: true,
        example: 'Fresh apples',
      ),
      FieldSpec(
        key: 'category',
        label: 'Category',
        kind: FieldKind.reference,
        clearable: true,
        aliases: ['category name'],
        example: 'Fruits',
        help: 'The NAME of an existing category (import categories first).',
      ),
      FieldSpec(
        key: 'unit',
        label: 'Unit',
        kind: FieldKind.reference,
        required: true,
        aliases: ['unit symbol'],
        example: 'kg',
        help: 'The SYMBOL of an existing unit (import units first).',
      ),
      FieldSpec(
        key: 'purchase_price',
        label: 'Purchase price',
        kind: FieldKind.money,
        aliases: ['cost price', 'cost'],
        example: '80.00',
      ),
      FieldSpec(
        key: 'selling_price',
        label: 'Selling price',
        kind: FieldKind.money,
        aliases: ['price', 'sale price'],
        example: '100.00',
      ),
      FieldSpec(
        key: 'price_includes_tax',
        label: 'Price includes tax',
        kind: FieldKind.boolean,
        example: 'no',
        help: 'yes or no.',
      ),
      FieldSpec(
        key: 'tax_rate',
        label: 'Tax rate',
        kind: FieldKind.reference,
        clearable: true,
        aliases: ['tax', 'tax name'],
        example: 'GST 5%',
        help: 'The NAME of an existing tax rate.',
      ),
      FieldSpec(
        key: 'reorder_level',
        label: 'Reorder level',
        kind: FieldKind.decimal,
        example: '10',
        help: 'Low-stock warning level. Stock quantity itself is never imported.',
      ),
      FieldSpec(
        key: 'currency',
        label: 'Currency',
        kind: FieldKind.text,
        importable: false,
        help: 'Reference only: the currency of the prices.',
      ),
      FieldSpec(
        key: 'status',
        label: 'Status',
        kind: FieldKind.text,
        example: 'active',
        help: 'active or archived. Empty keeps the current status. Stock is '
            'never changed by an import.',
      ),
    ],
  );

  @override
  DatasetSpec get spec => datasetSpec;

  @override
  String? get currencyCode => _currency;

  @override
  Future<Result<List<DataRecord>>> records() async {
    final currencyResult = await _settings.getCurrencyConfig();
    final currency = currencyResult.valueOrNull;
    if (currency == null) {
      return Result.failure(currencyResult.failureOrNull!);
    }
    _currency = currency.currencyCode;
    final categories = await _categories.search(includeArchived: true);
    final units = await _units.search(includeArchived: true);
    final rates = await _taxRates.list(includeArchived: true);
    final products = await _products.search(
      const ProductFilter(includeArchived: true),
    );
    for (final r in [categories, units, rates, products]) {
      if (r.isFailure) {
        return Result.failure(r.failureOrNull!);
      }
    }
    _categoryList = categories.valueOrNull!;
    _unitList = units.valueOrNull!;
    _taxList = rates.valueOrNull!;
    final list = products.valueOrNull!;
    _byId = {for (final p in list) p.id: p};
    return Result.success([
      for (final p in list)
        DataRecord(
          id: p.id,
          version: p.updatedAt.millisecondsSinceEpoch.toString(),
          archived: p.isArchived,
          values: _values(p),
        ),
    ]);
  }

  Map<String, String> _values(Product p) => {
    'sku': p.sku,
    'name': p.name,
    'barcode': p.barcode ?? '',
    'description': p.description ?? '',
    'category': _categoryName(p.categoryId),
    'unit': _unitSymbol(p.unitId),
    'purchase_price': p.purchasePrice.toPlainString(),
    'selling_price': p.sellingPrice.toPlainString(),
    'price_includes_tax': p.priceIncludesTax ? 'yes' : 'no',
    'tax_rate': _taxName(p.taxRateId),
    'reorder_level': p.reorderLevel.toDecimalString(),
    'currency': p.sellingPrice.currencyCode,
    'status': p.isArchived ? 'archived' : 'active',
  };

  String _categoryName(String? id) {
    for (final c in _categoryList) {
      if (c.id == id) {
        return c.name;
      }
    }
    return '';
  }

  String _unitSymbol(String id) {
    for (final u in _unitList) {
      if (u.id == id) {
        return u.symbol;
      }
    }
    return '';
  }

  String _taxName(String? id) {
    for (final t in _taxList) {
      if (t.id == id) {
        return t.name;
      }
    }
    return '';
  }

  /// The active record named [name] (an archived one only when no active
  /// one exists), or `null`.
  T? _find<T>(
    List<T> list,
    String name,
    String Function(T) nameOf,
    bool Function(T) archived,
  ) {
    T? found;
    for (final item in list) {
      if (keyOf(nameOf(item)) == keyOf(name)) {
        if (!archived(item)) {
          return item;
        }
        found ??= item;
      }
    }
    return found;
  }

  @override
  Future<RowCheck> check(
    Map<String, String> values,
    DataRecord? existing,
  ) async {
    final issues = <RowIssue>[];
    void bad(String field, String code, String message, {String? hint}) =>
        issues.add(
          RowIssue(
            row: 0,
            field: field,
            code: code,
            message: message,
            suggestion: hint,
          ),
        );

    final categoryName = (values['category'] ?? '').trim();
    String? categoryId;
    if (categoryName.isNotEmpty) {
      final c = _find<Category>(
        _categoryList,
        categoryName,
        (c) => c.name,
        (c) => c.isArchived,
      );
      if (c == null) {
        bad(
          'category',
          'unknown_category',
          'No category named "$categoryName".',
          hint: 'Import the categories first, or fix the name.',
        );
      } else {
        categoryId = c.id;
      }
    }
    final unitSymbol = (values['unit'] ?? '').trim();
    String? unitId;
    if (unitSymbol.isNotEmpty) {
      final u = _find<UnitOfMeasure>(
        _unitList,
        unitSymbol,
        (u) => u.symbol,
        (u) => u.isArchived,
      );
      if (u == null) {
        bad(
          'unit',
          'unknown_unit',
          'No unit with the symbol "$unitSymbol".',
          hint: 'Import the units first, or fix the symbol.',
        );
      } else {
        unitId = u.id;
      }
    }
    final taxName = (values['tax_rate'] ?? '').trim();
    String? taxRateId;
    if (taxName.isNotEmpty) {
      final t = _find<TaxRate>(
        _taxList,
        taxName,
        (t) => t.name,
        (t) => t.isArchived,
      );
      if (t == null) {
        bad(
          'tax_rate',
          'unknown_tax_rate',
          'No tax rate named "$taxName".',
          hint: 'Create the tax rate in Settings first, or fix the name.',
        );
      } else {
        taxRateId = t.id;
      }
    }
    final includesText = (values['price_includes_tax'] ?? '').trim();
    final includes = includesText.isEmpty ? false : parseYesNo(includesText);
    if (includes == null) {
      bad(
        'price_includes_tax',
        'invalid_boolean',
        '"$includesText" is not yes or no.',
      );
    }
    if (unitSymbol.isEmpty) {
      bad('unit', 'required', 'Unit is required.');
    }
    final status = canonicalStatus(
      values['status'] ?? '',
      fallback: existing?.values['status'] ?? 'active',
    );
    if (status == null) {
      issues.add(invalidStatusIssue);
    }
    if (issues.isNotEmpty) {
      return RowCheck(issues: issues, canonical: values);
    }

    final current = existing == null ? null : _byId[existing.id];
    final draft = ProductDraft(
      sku: (values['sku'] ?? '').trim(),
      barcode: (values['barcode'] ?? '').trim(),
      name: values['name'] ?? '',
      description: values['description'] ?? '',
      categoryId: categoryId,
      unitId: unitId!,
      purchasePrice: (values['purchase_price'] ?? '').trim(),
      sellingPrice: (values['selling_price'] ?? '').trim(),
      priceIncludesTax: includes!,
      taxRateId: taxRateId,
      taxCategoryId: current?.taxCategoryId,
      taxOverrideId: current?.taxOverrideId,
      reorderLevel: (values['reorder_level'] ?? '').trim(),
      imagePath: current?.imagePath,
    );
    final validated = await _validator.validate(
      draft,
      existing: current,
      allowBlankSku: current == null,
    );
    final fields = validated.valueOrNull;
    if (fields == null) {
      return RowCheck(
        issues: issuesFromFailure(validated.failureOrNull!, const {
          'unitId': 'unit',
          'categoryId': 'category',
          'taxRateId': 'tax_rate',
          'purchasePrice': 'purchase_price',
          'sellingPrice': 'selling_price',
          'reorderLevel': 'reorder_level',
        }),
        canonical: values,
      );
    }
    return RowCheck(
      issues: const [],
      canonical: {
        'sku': fields.sku ?? '',
        'name': fields.name,
        'barcode': fields.barcode ?? '',
        'description': fields.description ?? '',
        'category': categoryName.isEmpty
            ? ''
            : _categoryName(fields.categoryId),
        'unit': _unitSymbol(fields.unitId),
        'purchase_price': fields.purchasePrice.toPlainString(),
        'selling_price': fields.sellingPrice.toPlainString(),
        'price_includes_tax': fields.priceIncludesTax ? 'yes' : 'no',
        'tax_rate': taxName.isEmpty ? '' : _taxName(fields.taxRateId),
        'reorder_level': fields.reorderLevel.toDecimalString(),
        'currency': fields.sellingPrice.currencyCode,
        'status': status ?? 'active',
      },
    );
  }

  @override
  Map<String, String> uniqueKeys(Map<String, String> values) {
    final sku = (values['sku'] ?? '').trim().toUpperCase();
    final barcode = (values['barcode'] ?? '').trim().toUpperCase();
    return {
      if (sku.isNotEmpty) 'sku': sku,
      if (barcode.isNotEmpty) 'barcode': barcode,
    };
  }

  @override
  String? possibleDuplicate(Map<String, String> values, {String? excludeId}) =>
      null;

  ProductDraft _draftFor(Map<String, String> v, Product? current) {
    String? idOf<T>(
      List<T> list,
      String name,
      String Function(T) nameOf,
      bool Function(T) archived,
      String Function(T) idOfItem,
    ) {
      if (name.trim().isEmpty) {
        return null;
      }
      final item = _find<T>(list, name, nameOf, archived);
      return item == null ? null : idOfItem(item);
    }

    return ProductDraft(
      sku: (v['sku'] ?? '').trim(),
      barcode: (v['barcode'] ?? '').trim(),
      name: v['name'] ?? '',
      description: v['description'] ?? '',
      categoryId: idOf<Category>(
        _categoryList,
        v['category'] ?? '',
        (c) => c.name,
        (c) => c.isArchived,
        (c) => c.id,
      ),
      unitId:
          idOf<UnitOfMeasure>(
            _unitList,
            v['unit'] ?? '',
            (u) => u.symbol,
            (u) => u.isArchived,
            (u) => u.id,
          ) ??
          '',
      purchasePrice: (v['purchase_price'] ?? '').trim(),
      sellingPrice: (v['selling_price'] ?? '').trim(),
      priceIncludesTax: parseYesNo(v['price_includes_tax'] ?? '') ?? false,
      taxRateId: idOf<TaxRate>(
        _taxList,
        v['tax_rate'] ?? '',
        (t) => t.name,
        (t) => t.isArchived,
        (t) => t.id,
      ),
      taxCategoryId: current?.taxCategoryId,
      taxOverrideId: current?.taxOverrideId,
      reorderLevel: (v['reorder_level'] ?? '').trim(),
      imagePath: current?.imagePath,
    );
  }

  @override
  Future<Result<String>> create(Map<String, String> values) async {
    final result = await _create(_draftFor(values, null));
    final product = result.valueOrNull;
    if (product == null) {
      return Result.failure(result.failureOrNull!);
    }
    if (values['status'] == 'archived') {
      final done = await _archive(product.id);
      if (done.isFailure) {
        return Result.failure(done.failureOrNull!);
      }
    }
    return Result.success(product.id);
  }

  @override
  Future<Result<void>> update(String id, Map<String, String> values) async {
    final wantArchived = values['status'] == 'archived';
    final wasArchived = _byId[id]?.isArchived ?? false;
    if (!wantArchived && wasArchived) {
      // restore first: an archived product may not be edited
      final restored = await _restore(id);
      if (restored.isFailure) {
        return restored;
      }
    }
    final result = await _update(id, _draftFor(values, _byId[id]));
    if (result.isFailure) {
      return Result.failure(result.failureOrNull!);
    }
    if (wantArchived && !wasArchived) {
      return _archive(id);
    }
    return const Result.success(null);
  }
}
