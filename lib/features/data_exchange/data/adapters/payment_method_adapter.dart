import 'package:inventrix/core/result/result.dart';
import 'package:inventrix/core/validators/validators.dart';
import 'package:inventrix/features/data_exchange/data/adapters/adapter_support.dart';
import 'package:inventrix/features/data_exchange/domain/entities/data_record.dart';
import 'package:inventrix/features/data_exchange/domain/entities/dataset_spec.dart';
import 'package:inventrix/features/data_exchange/domain/entities/import_models.dart';
import 'package:inventrix/features/data_exchange/domain/services/dataset_adapter.dart';
import 'package:inventrix/features/payments/domain/entities/payment_method.dart';
import 'package:inventrix/features/payments/domain/repositories/payment_method_repository.dart';
import 'package:inventrix/features/payments/domain/usecases/manage_payment_methods.dart';

/// Payment methods (Cash, UPI, Card...). Business key: the name. A method
/// cannot be renamed by import (past payments show its name); it can be
/// added, archived and restored.
final class PaymentMethodAdapter implements DatasetAdapter {
  /// Creates the adapter.
  PaymentMethodAdapter({
    required PaymentMethodRepository methods,
    required CreatePaymentMethod create,
    required SetPaymentMethodArchived setArchived,
  }) : _methods = methods,
       _create = create,
       _setArchived = setArchived;

  final PaymentMethodRepository _methods;
  final CreatePaymentMethod _create;
  final SetPaymentMethodArchived _setArchived;
  Map<String, PaymentMethod> _byId = {};

  /// The file contract.
  static const DatasetSpec datasetSpec = DatasetSpec(
    id: 'payment_methods',
    label: 'Payment methods',
    description: 'Cash, UPI, card and other ways of paying.',
    titleField: 'name',
    matchKeyFields: ['name'],
    fields: [
      FieldSpec(
        key: 'id',
        label: 'ID',
        kind: FieldKind.text,
        technical: true,
        help: 'Internal id. Leave empty for new methods.',
      ),
      FieldSpec(
        key: 'name',
        label: 'Name',
        kind: FieldKind.text,
        required: true,
        example: 'UPI',
        help: 'Unique, up to 40 characters. Cannot be renamed by import.',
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
    final result = await _methods.list(includeArchived: true);
    final list = result.valueOrNull;
    if (list == null) {
      return Result.failure(result.failureOrNull!);
    }
    _byId = {for (final m in list) m.id: m};
    return Result.success([
      for (final m in list)
        DataRecord(
          id: m.id,
          version:
              '${m.createdAt.millisecondsSinceEpoch}-'
              '${m.archivedAt?.millisecondsSinceEpoch ?? 0}',
          archived: m.isArchived,
          values: {
            'name': m.name,
            'status': m.isArchived ? 'archived' : 'active',
          },
        ),
    ]);
  }

  @override
  Future<RowCheck> check(
    Map<String, String> values,
    DataRecord? existing,
  ) async {
    final name = (values['name'] ?? '').trim();
    final issues = <RowIssue>[];
    final error = Validators.requiredText(name, label: 'Name', maxLength: 40);
    if (error != null) {
      issues.add(
        RowIssue(row: 0, field: 'name', code: 'invalid_value', message: error),
      );
    }
    if (existing != null && existing.values['name'] != name) {
      issues.add(
        const RowIssue(
          row: 0,
          field: 'name',
          code: 'not_supported',
          message: 'A payment method cannot be renamed by import.',
          suggestion: 'Add a new method instead.',
        ),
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
      canonical: {'name': name, 'status': status ?? 'active'},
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
    final created = await _create(values['name'] ?? '');
    final method = created.valueOrNull;
    if (method == null) {
      return Result.failure(created.failureOrNull!);
    }
    if (values['status'] == 'archived') {
      final done = await _setArchived(method.id, archived: true);
      if (done.isFailure) {
        return Result.failure(done.failureOrNull!);
      }
    }
    return Result.success(method.id);
  }

  @override
  Future<Result<void>> update(String id, Map<String, String> values) =>
      _setArchived(id, archived: values['status'] == 'archived');
}
