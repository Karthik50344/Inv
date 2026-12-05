import 'package:inventrix/core/result/result.dart';
import 'package:inventrix/features/data_exchange/data/adapters/adapter_support.dart';
import 'package:inventrix/features/data_exchange/domain/entities/data_record.dart';
import 'package:inventrix/features/data_exchange/domain/entities/dataset_spec.dart';
import 'package:inventrix/features/data_exchange/domain/entities/import_models.dart';
import 'package:inventrix/features/data_exchange/domain/services/dataset_adapter.dart';
import 'package:inventrix/features/products/domain/entities/unit_of_measure.dart';
import 'package:inventrix/features/products/domain/repositories/unit_repository.dart';
import 'package:inventrix/features/products/domain/usecases/archive_unit.dart';
import 'package:inventrix/features/products/domain/usecases/create_unit.dart';
import 'package:inventrix/features/products/domain/usecases/restore_unit.dart';
import 'package:inventrix/features/products/domain/usecases/update_unit.dart';

/// Units of measurement. Business key: the symbol.
final class UnitAdapter implements DatasetAdapter {
  /// Creates the adapter.
  UnitAdapter({
    required UnitRepository units,
    required CreateUnit create,
    required UpdateUnit update,
    required ArchiveUnit archive,
    required RestoreUnit restore,
  }) : _units = units,
       _create = create,
       _update = update,
       _archive = archive,
       _restore = restore;

  final UnitRepository _units;
  final CreateUnit _create;
  final UpdateUnit _update;
  final ArchiveUnit _archive;
  final RestoreUnit _restore;
  Map<String, bool> _archived = {};

  /// The file contract.
  static const DatasetSpec datasetSpec = DatasetSpec(
    id: 'units',
    label: 'Units of measurement',
    description: 'Pieces, kilograms, litres... with their decimal precision.',
    titleField: 'name',
    matchKeyFields: ['symbol'],
    fields: [
      FieldSpec(
        key: 'id',
        label: 'ID',
        kind: FieldKind.text,
        technical: true,
        help: 'Internal id. Leave empty for new units.',
      ),
      FieldSpec(
        key: 'name',
        label: 'Name',
        kind: FieldKind.text,
        required: true,
        example: 'Kilogram',
        help: 'Up to 40 characters.',
      ),
      FieldSpec(
        key: 'symbol',
        label: 'Symbol',
        kind: FieldKind.text,
        required: true,
        example: 'kg',
        help: 'Unique, up to 10 characters. Products refer to it.',
      ),
      FieldSpec(
        key: 'decimal_places',
        label: 'Decimal places',
        kind: FieldKind.integer,
        required: true,
        example: '3',
        help: 'Quantity precision, 0 to 3.',
      ),
      FieldSpec(
        key: 'status',
        label: 'Status',
        kind: FieldKind.text,
        example: 'active',
        help: 'active or archived. Empty keeps the current status.',
      ),
    ],
  );

  @override
  DatasetSpec get spec => datasetSpec;

  @override
  String? get currencyCode => null;

  @override
  Future<Result<List<DataRecord>>> records() async {
    final result = await _units.search(includeArchived: true);
    final list = result.valueOrNull;
    if (list == null) {
      return Result.failure(result.failureOrNull!);
    }
    _archived = {for (final u in list) u.id: u.isArchived};
    return Result.success([
      for (final u in list)
        DataRecord(
          id: u.id,
          version: u.updatedAt.millisecondsSinceEpoch.toString(),
          archived: u.isArchived,
          values: _values(u),
        ),
    ]);
  }

  Map<String, String> _values(UnitOfMeasure u) => {
    'name': u.name,
    'symbol': u.symbol,
    'decimal_places': '${u.decimalPlaces}',
    'status': u.isArchived ? 'archived' : 'active',
  };

  @override
  Future<RowCheck> check(
    Map<String, String> values,
    DataRecord? existing,
  ) async {
    final name = (values['name'] ?? '').trim();
    final symbol = (values['symbol'] ?? '').trim();
    final places = int.tryParse((values['decimal_places'] ?? '').trim());
    final issues = <RowIssue>[];
    if (places == null) {
      issues.add(
        const RowIssue(
          row: 0,
          field: 'decimal_places',
          code: 'invalid_value',
          message: 'Decimal places must be a whole number from 0 to 3.',
        ),
      );
    }
    final errors = validateUnitFields(
      name: name,
      symbol: symbol,
      decimalPlaces: places ?? 0,
    );
    if (!errors.isEmpty) {
      issues.addAll(
        issuesFromFailure(errors.toFailure(), {
          'decimalPlaces': 'decimal_places',
        }),
      );
    }
    final status = canonicalStatus(
      values['status'] ?? '',
      fallback: existing?.values['status'] ?? 'active',
    );
    if (status == null) {
      issues.add(invalidStatusIssue);
    }
    return RowCheck(
      issues: issues,
      canonical: {
        ...values,
        'name': name,
        'symbol': symbol,
        'decimal_places': places == null ? '' : '$places',
        'status': status ?? 'active',
      },
    );
  }

  @override
  Map<String, String> uniqueKeys(Map<String, String> values) {
    final symbol = keyOf(values['symbol'] ?? '');
    return symbol.isEmpty ? const {} : {'symbol': symbol};
  }

  @override
  String? possibleDuplicate(Map<String, String> values, {String? excludeId}) =>
      null;

  @override
  Future<Result<String>> create(Map<String, String> values) async {
    final result = await _create(
      name: values['name'] ?? '',
      symbol: values['symbol'] ?? '',
      decimalPlaces: int.parse(values['decimal_places'] ?? '0'),
    );
    final unit = result.valueOrNull;
    if (unit == null) {
      return Result.failure(result.failureOrNull!);
    }
    if (values['status'] == 'archived') {
      final done = await _archive(unit.id);
      if (done.isFailure) {
        return Result.failure(done.failureOrNull!);
      }
    }
    return Result.success(unit.id);
  }

  @override
  Future<Result<void>> update(String id, Map<String, String> values) async {
    final wantArchived = values['status'] == 'archived';
    final wasArchived = _archived[id] ?? false;
    if (!wantArchived && wasArchived) {
      // restore first: an archived record may not be edited
      final restored = await _restore(id);
      if (restored.isFailure) {
        return restored;
      }
    }
    final result = await _update(
      id: id,
      name: values['name'] ?? '',
      symbol: values['symbol'] ?? '',
      decimalPlaces: int.parse(values['decimal_places'] ?? '0'),
    );
    if (result.isFailure) {
      return Result.failure(result.failureOrNull!);
    }
    if (wantArchived && !wasArchived) {
      return _archive(id);
    }
    return const Result.success(null);
  }
}
