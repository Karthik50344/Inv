import 'package:inventrix/core/result/result.dart';
import 'package:inventrix/core/validators/field_errors.dart';
import 'package:inventrix/features/categories/domain/entities/category.dart';
import 'package:inventrix/features/categories/domain/repositories/category_repository.dart';
import 'package:inventrix/features/categories/domain/usecases/create_category.dart';
import 'package:inventrix/features/categories/domain/usecases/update_category.dart';
import 'package:inventrix/features/data_exchange/data/adapters/adapter_support.dart';
import 'package:inventrix/features/data_exchange/domain/entities/data_record.dart';
import 'package:inventrix/features/data_exchange/domain/entities/dataset_spec.dart';
import 'package:inventrix/features/data_exchange/domain/entities/import_models.dart';
import 'package:inventrix/features/data_exchange/domain/services/dataset_adapter.dart';

/// Product categories. Business key: the name.
final class CategoryAdapter implements DatasetAdapter {
  /// Creates the adapter.
  CategoryAdapter({
    required CategoryRepository categories,
    required CreateCategory create,
    required UpdateCategory update,
  }) : _categories = categories,
       _create = create,
       _update = update;

  final CategoryRepository _categories;
  final CreateCategory _create;
  final UpdateCategory _update;

  /// The file contract.
  static const DatasetSpec datasetSpec = DatasetSpec(
    id: 'categories',
    label: 'Product categories',
    description: 'Groups that products belong to.',
    titleField: 'name',
    matchKeyFields: ['name'],
    fields: [
      FieldSpec(
        key: 'id',
        label: 'ID',
        kind: FieldKind.text,
        technical: true,
        help: 'Internal id. Leave empty for new categories.',
      ),
      FieldSpec(
        key: 'name',
        label: 'Name',
        kind: FieldKind.text,
        required: true,
        example: 'Fruits',
        help: 'Unique name, up to 80 characters.',
      ),
      FieldSpec(
        key: 'description',
        label: 'Description',
        kind: FieldKind.text,
        clearable: true,
        example: 'Fresh fruit',
        help: 'Optional, up to 300 characters.',
      ),
      FieldSpec(
        key: 'status',
        label: 'Status',
        kind: FieldKind.text,
        importable: false,
        example: 'active',
        help: 'Reference only: active or archived.',
      ),
    ],
  );

  @override
  DatasetSpec get spec => datasetSpec;

  @override
  String? get currencyCode => null;

  @override
  Future<Result<List<DataRecord>>> records() async {
    final result = await _categories.search(includeArchived: true);
    final list = result.valueOrNull;
    if (list == null) {
      return Result.failure(result.failureOrNull!);
    }
    return Result.success([
      for (final c in list)
        DataRecord(
          id: c.id,
          version: c.updatedAt.millisecondsSinceEpoch.toString(),
          archived: c.isArchived,
          values: _values(c),
        ),
    ]);
  }

  Map<String, String> _values(Category c) => {
    'name': c.name,
    'description': c.description ?? '',
    'status': c.isArchived ? 'archived' : 'active',
  };

  @override
  Future<RowCheck> check(
    Map<String, String> values,
    DataRecord? existing,
  ) async {
    final name = (values['name'] ?? '').trim();
    final description = (values['description'] ?? '').trim();
    final FieldErrors errors = validateCategoryFields(name, description);
    final failure = errors.isEmpty ? null : errors.toFailure();
    return RowCheck(
      issues: failure == null ? const [] : issuesFromFailure(failure, const {}),
      canonical: {
        ...values,
        'name': name,
        'description': description,
        'status': existing == null
            ? 'active'
            : (existing.values['status'] ?? 'active'),
      },
    );
  }

  @override
  Map<String, String> uniqueKeys(Map<String, String> values) {
    final name = keyOf(values['name'] ?? '');
    return name.isEmpty ? const {} : {'name': name};
  }

  @override
  String? possibleDuplicate(Map<String, String> values, {String? excludeId}) =>
      null;

  @override
  Future<Result<String>> create(Map<String, String> values) async {
    final result = await _create(
      name: values['name'] ?? '',
      description: values['description'],
    );
    final category = result.valueOrNull;
    return category == null
        ? Result.failure(result.failureOrNull!)
        : Result.success(category.id);
  }

  @override
  Future<Result<void>> update(String id, Map<String, String> values) async {
    final result = await _update(
      id: id,
      name: values['name'] ?? '',
      description: values['description'],
    );
    return result.isFailure
        ? Result.failure(result.failureOrNull!)
        : const Result.success(null);
  }
}
