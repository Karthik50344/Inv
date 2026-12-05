import 'package:inventrix/core/result/result.dart';
import 'package:inventrix/features/data_exchange/data/adapters/adapter_support.dart';
import 'package:inventrix/features/data_exchange/domain/entities/data_record.dart';
import 'package:inventrix/features/data_exchange/domain/entities/dataset_spec.dart';
import 'package:inventrix/features/data_exchange/domain/entities/import_models.dart';
import 'package:inventrix/features/data_exchange/domain/services/dataset_adapter.dart';
import 'package:inventrix/features/settings/domain/repositories/settings_repository.dart';
import 'package:inventrix/shared/domain/services/party_validation.dart';
import 'package:inventrix/shared/domain/value_objects/money.dart';

/// A customer or supplier as the importer sees it.
final class PartyView {
  /// Creates a view.
  const PartyView({
    required this.id,
    required this.name,
    required this.openingBalance,
    required this.updatedAt,
    required this.archived,
    this.phone,
    this.email,
    this.address,
    this.city,
    this.state,
    this.postalCode,
    this.taxId,
    this.notes,
  });

  /// Internal id.
  final String id;

  /// Name.
  final String name;

  /// Phone.
  final String? phone;

  /// E-mail.
  final String? email;

  /// Address.
  final String? address;

  /// City.
  final String? city;

  /// State.
  final String? state;

  /// Postal code.
  final String? postalCode;

  /// Tax id (GSTIN).
  final String? taxId;

  /// Notes.
  final String? notes;

  /// Opening balance (reference only, never imported).
  final Money openingBalance;

  /// Last update.
  final DateTime updatedAt;

  /// Whether archived.
  final bool archived;
}

/// The file contract of a customer or supplier dataset.
DatasetSpec partyDatasetSpec({
  required String id,
  required String label,
  required String description,
}) => DatasetSpec(
  id: id,
  label: label,
  description: description,
  titleField: 'name',
  fields: const [
    FieldSpec(
      key: 'id',
      label: 'ID',
      kind: FieldKind.text,
      technical: true,
      help: 'Internal id. Leave empty for new records.',
    ),
    FieldSpec(
      key: 'name',
      label: 'Name',
      kind: FieldKind.text,
      required: true,
      example: 'Arun Traders',
    ),
    FieldSpec(
      key: 'phone',
      label: 'Phone',
      kind: FieldKind.text,
      clearable: true,
      example: '9876543210',
    ),
    FieldSpec(
      key: 'email',
      label: 'Email',
      kind: FieldKind.text,
      clearable: true,
      example: 'arun@example.com',
    ),
    FieldSpec(
      key: 'address',
      label: 'Address',
      kind: FieldKind.text,
      clearable: true,
      example: '12 Market Road',
    ),
    FieldSpec(
      key: 'city',
      label: 'City',
      kind: FieldKind.text,
      clearable: true,
      example: 'Chennai',
    ),
    FieldSpec(
      key: 'state',
      label: 'State',
      kind: FieldKind.text,
      clearable: true,
      example: 'Tamil Nadu',
    ),
    FieldSpec(
      key: 'postal_code',
      label: 'Postal code',
      kind: FieldKind.text,
      clearable: true,
      aliases: ['pincode', 'pin'],
      example: '600001',
    ),
    FieldSpec(
      key: 'tax_id',
      label: 'Tax ID (GSTIN)',
      kind: FieldKind.text,
      clearable: true,
      aliases: ['gstin', 'tax id', 'gst'],
      example: '33ABCDE1234F1Z5',
    ),
    FieldSpec(
      key: 'notes',
      label: 'Notes',
      kind: FieldKind.text,
      clearable: true,
    ),
    FieldSpec(
      key: 'opening_balance',
      label: 'Opening balance',
      kind: FieldKind.money,
      importable: false,
      help: 'Reference only. Balances are never changed by an import.',
    ),
    FieldSpec(
      key: 'currency',
      label: 'Currency',
      kind: FieldKind.text,
      importable: false,
      help: 'Reference only: the currency of the amounts.',
    ),
    FieldSpec(
      key: 'status',
      label: 'Status',
      kind: FieldKind.text,
      importable: false,
      help: 'Reference only: active or archived.',
    ),
  ],
);

/// Customers or suppliers. They have no unique business key: rows match by
/// id; a new row that looks like an existing party (same phone, e-mail or
/// tax id) is reported as ambiguous instead of creating a duplicate.
final class PartyAdapter implements DatasetAdapter {
  /// Creates the adapter from the party specific pieces.
  PartyAdapter({
    required this.spec,
    required Future<Result<List<PartyView>>> Function() load,
    required Future<Result<String>> Function(PartyDraft draft) create,
    required Future<Result<void>> Function(String id, PartyDraft draft) update,
    required SettingsRepository settings,
  }) : _load = load,
       _create = create,
       _update = update,
       _settings = settings;

  @override
  final DatasetSpec spec;

  final Future<Result<List<PartyView>>> Function() _load;
  final Future<Result<String>> Function(PartyDraft draft) _create;
  final Future<Result<void>> Function(String id, PartyDraft draft) _update;
  final SettingsRepository _settings;
  String? _currency;
  List<PartyView> _parties = const [];

  static const Map<String, String> _fieldMap = {'postalCode': 'postal_code', 'taxId': 'tax_id', 'openingBalance': 'opening_balance'};

  @override
  String? get currencyCode => _currency;

  @override
  Future<Result<List<DataRecord>>> records() async {
    final currency = await _settings.getCurrencyConfig();
    final config = currency.valueOrNull;
    if (config == null) {
      return Result.failure(currency.failureOrNull!);
    }
    _currency = config.currencyCode;
    final result = await _load();
    final list = result.valueOrNull;
    if (list == null) {
      return Result.failure(result.failureOrNull!);
    }
    _parties = list;
    return Result.success([
      for (final p in list)
        DataRecord(
          id: p.id,
          version: p.updatedAt.millisecondsSinceEpoch.toString(),
          archived: p.archived,
          values: {
            'name': p.name,
            'phone': p.phone ?? '',
            'email': p.email ?? '',
            'address': p.address ?? '',
            'city': p.city ?? '',
            'state': p.state ?? '',
            'postal_code': p.postalCode ?? '',
            'tax_id': p.taxId ?? '',
            'notes': p.notes ?? '',
            'opening_balance': p.openingBalance.toPlainString(),
            'currency': p.openingBalance.currencyCode,
            'status': p.archived ? 'archived' : 'active',
          },
        ),
    ]);
  }

  PartyDraft _draft(Map<String, String> v) => PartyDraft(
    name: v['name'] ?? '',
    phone: v['phone'] ?? '',
    email: v['email'] ?? '',
    address: v['address'] ?? '',
    city: v['city'] ?? '',
    state: v['state'] ?? '',
    postalCode: v['postal_code'] ?? '',
    taxId: v['tax_id'] ?? '',
    notes: v['notes'] ?? '',
    // The opening balance is a financial figure: it is carried over from
    // the existing record unchanged, never taken from the file.
    openingBalance: v['opening_balance'] ?? '',
  );

  @override
  Future<RowCheck> check(
    Map<String, String> values,
    DataRecord? existing,
  ) async {
    final currency = (await _settings.getCurrencyConfig()).valueOrNull;
    if (currency == null) {
      return const RowCheck(
        issues: [
          RowIssue(
            row: 0,
            code: 'settings',
            message: 'The currency settings cannot be read.',
          ),
        ],
        canonical: {},
      );
    }
    final validated = validatePartyDraft(_draft(values), currency);
    final fields = validated.valueOrNull;
    if (fields == null) {
      return RowCheck(
        issues: issuesFromFailure(validated.failureOrNull!, _fieldMap),
        canonical: values,
      );
    }
    return RowCheck(
      issues: const [],
      canonical: {
        'name': fields.name,
        'phone': fields.phone ?? '',
        'email': fields.email ?? '',
        'address': fields.address ?? '',
        'city': fields.city ?? '',
        'state': fields.state ?? '',
        'postal_code': fields.postalCode ?? '',
        'tax_id': fields.taxId ?? '',
        'notes': fields.notes ?? '',
        'opening_balance': fields.openingBalance.toPlainString(),
        'currency': fields.openingBalance.currencyCode,
        'status': existing == null
            ? 'active'
            : (existing.values['status'] ?? 'active'),
      },
    );
  }

  @override
  Map<String, String> uniqueKeys(Map<String, String> values) => const {};

  String _digits(String s) => s.replaceAll(RegExp(r'\D'), '');

  @override
  String? possibleDuplicate(Map<String, String> values, {String? excludeId}) {
    final phone = _digits(values['phone'] ?? '');
    final email = (values['email'] ?? '').trim().toLowerCase();
    final taxId = (values['tax_id'] ?? '').trim().toUpperCase();
    for (final p in _parties) {
      if (p.id == excludeId) {
        continue;
      }
      if (taxId.isNotEmpty && (p.taxId ?? '').trim().toUpperCase() == taxId) {
        return '"${p.name}" has the same tax ID';
      }
      if (phone.length >= 6 && _digits(p.phone ?? '') == phone) {
        return '"${p.name}" has the same phone number';
      }
      if (email.isNotEmpty && (p.email ?? '').trim().toLowerCase() == email) {
        return '"${p.name}" has the same e-mail';
      }
    }
    return null;
  }

  @override
  Future<Result<String>> create(Map<String, String> values) =>
      _create(_draft(values));

  @override
  Future<Result<void>> update(String id, Map<String, String> values) =>
      _update(id, _draft(values));
}
