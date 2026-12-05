import 'package:inventrix/core/errors/failure.dart';
import 'package:inventrix/core/result/result.dart';
import 'package:inventrix/features/data_exchange/data/adapters/adapter_support.dart';
import 'package:inventrix/features/data_exchange/domain/entities/data_record.dart';
import 'package:inventrix/features/data_exchange/domain/entities/dataset_spec.dart';
import 'package:inventrix/features/data_exchange/domain/entities/import_models.dart';
import 'package:inventrix/features/data_exchange/domain/services/dataset_adapter.dart';
import 'package:inventrix/features/product_classification/domain/entities/product_classification.dart';
import 'package:inventrix/features/product_classification/domain/repositories/product_classification_repository.dart';
import 'package:inventrix/features/product_classification/domain/services/classification_validator.dart';
import 'package:inventrix/features/product_classification/domain/usecases/classification_use_cases.dart';
import 'package:inventrix/features/products/domain/entities/product.dart';
import 'package:inventrix/features/products/domain/entities/product_filter.dart';
import 'package:inventrix/features/products/domain/repositories/product_repository.dart';

/// HSN / SAC (and other) classification codes of products. A code belongs to
/// one product, referred to by its SKU. Business key: product SKU + system +
/// code. Removing a code, moving it to another product and un-setting the
/// primary code are not done by import.
final class ClassificationAdapter implements DatasetAdapter {
  /// Creates the adapter.
  ClassificationAdapter({
    required ProductRepository products,
    required ProductClassificationRepository classifications,
    required AddProductClassification add,
    required UpdateProductClassification update,
    required SetPrimaryProductClassification setPrimary,
  }) : _products = products,
       _classifications = classifications,
       _add = add,
       _update = update,
       _setPrimary = setPrimary;

  final ProductRepository _products;
  final ProductClassificationRepository _classifications;
  final AddProductClassification _add;
  final UpdateProductClassification _update;
  final SetPrimaryProductClassification _setPrimary;

  Map<String, ProductClassification> _byId = {};
  Map<String, Product> _productBySku = {};

  /// The file contract.
  static const DatasetSpec datasetSpec = DatasetSpec(
    id: 'classifications',
    label: 'Product classifications (HSN/SAC)',
    description: 'HSN / SAC codes of your products.',
    titleField: 'code',
    matchKeyFields: ['product_sku', 'system', 'code'],
    dependsOn: ['products'],
    fields: [
      FieldSpec(
        key: 'id',
        label: 'ID',
        kind: FieldKind.text,
        technical: true,
        help: 'Internal id. Leave empty for new codes.',
      ),
      FieldSpec(
        key: 'product_sku',
        label: 'Product SKU',
        kind: FieldKind.reference,
        required: true,
        aliases: ['sku'],
        example: 'FR001',
        help: 'The SKU of an existing product (import products first).',
      ),
      FieldSpec(
        key: 'system',
        label: 'System',
        kind: FieldKind.text,
        required: true,
        example: 'hsn',
        help: 'hsn, sac, hs or your own system name.',
      ),
      FieldSpec(
        key: 'code',
        label: 'Code',
        kind: FieldKind.text,
        required: true,
        example: '080810',
        help: 'HSN: 4-8 digits, SAC: 6 digits.',
      ),
      FieldSpec(
        key: 'type',
        label: 'Type',
        kind: FieldKind.text,
        required: true,
        example: 'goods',
        help: 'goods, services or other. HSN is for goods, SAC for services.',
      ),
      FieldSpec(
        key: 'description',
        label: 'Description',
        kind: FieldKind.text,
        clearable: true,
        example: 'Fresh apples',
      ),
      FieldSpec(
        key: 'country',
        label: 'Country',
        kind: FieldKind.text,
        clearable: true,
        example: 'IN',
        help: '2-letter country code.',
      ),
      FieldSpec(
        key: 'is_primary',
        label: 'Primary',
        kind: FieldKind.boolean,
        example: 'yes',
        help: 'yes makes this the product\'s primary code.',
      ),
    ],
  );

  @override
  DatasetSpec get spec => datasetSpec;

  @override
  String? get currencyCode => null;

  @override
  Future<Result<List<DataRecord>>> records() async {
    final products = await _products.search(
      const ProductFilter(includeArchived: true),
    );
    final list = products.valueOrNull;
    if (list == null) {
      return Result.failure(products.failureOrNull!);
    }
    _productBySku = {for (final p in list) p.sku.toUpperCase(): p};
    _byId = {};
    final records = <DataRecord>[];
    for (final p in list) {
      final found = await _classifications.listForProduct(p.id);
      final items = found.valueOrNull;
      if (items == null) {
        return Result.failure(found.failureOrNull!);
      }
      for (final c in items) {
        _byId[c.id] = c;
        records.add(
          DataRecord(
            id: c.id,
            version: c.updatedAt.millisecondsSinceEpoch.toString(),
            values: {
              'product_sku': p.sku,
              'system': c.system.code,
              'code': c.code,
              'type': c.type.code,
              'description': c.description ?? '',
              'country': c.countryCode ?? '',
              'is_primary': c.isPrimary ? 'yes' : 'no',
            },
          ),
        );
      }
    }
    return Result.success(records);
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
    final sku = (values['product_sku'] ?? '').trim();
    final product = _productBySku[sku.toUpperCase()];
    if (product == null) {
      bad(
        'product_sku',
        'unknown_product',
        'No product has the SKU "$sku".',
        hint: 'Import the products first, or fix the SKU.',
      );
    }
    if (existing != null &&
        product != null &&
        _byId[existing.id]?.productId != product.id) {
      bad(
        'product_sku',
        'not_supported',
        'A code cannot be moved to another product by import.',
      );
    }
    final typeText = (values['type'] ?? '').trim().toLowerCase();
    final type = ClassificationType.values
        .where((t) => t.code == typeText)
        .firstOrNull;
    if (type == null) {
      bad('type', 'invalid_value', 'Type must be goods, services or other.');
    }
    final primaryText = (values['is_primary'] ?? '').trim();
    final primary = primaryText.isEmpty ? false : parseYesNo(primaryText);
    if (primary == null) {
      bad('is_primary', 'invalid_boolean', '"$primaryText" is not yes or no.');
    }
    if (existing != null &&
        existing.values['is_primary'] == 'yes' &&
        primary == false) {
      bad(
        'is_primary',
        'not_supported',
        'The primary code cannot be un-set by import.',
        hint: 'Make another code of this product primary instead.',
      );
    }
    if (product == null || type == null) {
      return RowCheck(issues: issues, canonical: values);
    }
    final built = ClassificationValidator.build(
      id: existing?.id ?? 'new',
      productId: product.id,
      systemText: values['system'] ?? '',
      codeText: values['code'] ?? '',
      type: type,
      isPrimary: primary ?? false,
      now: DateTime.utc(2000),
      descriptionText: values['description'] ?? '',
      countryText: values['country'] ?? '',
    );
    final c = built.valueOrNull;
    if (c == null) {
      issues.addAll(
        issuesFromFailure(built.failureOrNull!, const {'country': 'country'}),
      );
      return RowCheck(issues: issues, canonical: values);
    }
    return RowCheck(
      issues: issues,
      canonical: {
        'product_sku': product.sku,
        'system': c.system.code,
        'code': c.code,
        'type': c.type.code,
        'description': c.description ?? '',
        'country': c.countryCode ?? '',
        'is_primary': (primary ?? false) ? 'yes' : 'no',
      },
    );
  }

  @override
  Map<String, String> uniqueKeys(Map<String, String> values) {
    final sku = (values['product_sku'] ?? '').trim().toUpperCase();
    final system = (values['system'] ?? '').trim().toLowerCase();
    final code = (values['code'] ?? '').replaceAll(RegExp(r'[\s.\-]'), '').toUpperCase();
    if (sku.isEmpty || system.isEmpty || code.isEmpty) {
      return const {};
    }
    return {'classification': '$sku|$system|$code'};
  }

  @override
  String? possibleDuplicate(Map<String, String> values, {String? excludeId}) =>
      null;

  @override
  Future<Result<String>> create(Map<String, String> values) async {
    final product = _productBySku[(values['product_sku'] ?? '').toUpperCase()];
    if (product == null) {
      return Result.failure(
        _failure('No product has the SKU "${values['product_sku']}".'),
      );
    }
    final created = await _add(
      productId: product.id,
      system: values['system'] ?? '',
      code: values['code'] ?? '',
      type: ClassificationType.parse(values['type'] ?? ''),
      description: values['description'] ?? '',
      country: values['country'] ?? '',
      makePrimary: values['is_primary'] == 'yes',
    );
    final c = created.valueOrNull;
    return c == null
        ? Result.failure(created.failureOrNull!)
        : Result.success(c.id);
  }

  @override
  Future<Result<void>> update(String id, Map<String, String> values) async {
    final existing = _byId[id];
    if (existing == null) {
      return Result.failure(_failure('The classification no longer exists.'));
    }
    final done = await _update(
      existing: existing,
      system: values['system'] ?? '',
      code: values['code'] ?? '',
      type: ClassificationType.parse(values['type'] ?? ''),
      description: values['description'] ?? '',
      country: values['country'] ?? '',
    );
    if (done.isFailure) {
      return done;
    }
    if (values['is_primary'] == 'yes' && !existing.isPrimary) {
      return _setPrimary(existing.productId, id);
    }
    return const Result.success(null);
  }

  Failure _failure(String message) => ValidationFailure(message);
}
