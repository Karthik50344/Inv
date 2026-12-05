import 'package:equatable/equatable.dart';

/// What kind of value a field holds.
enum FieldKind {
  /// Free text.
  text,

  /// Whole number.
  integer,

  /// Decimal quantity.
  decimal,

  /// Money in the configured currency.
  money,

  /// Yes / no.
  boolean,

  /// A reference to another record, by a stable business key (for example a
  /// category name), never by a database id of another installation.
  reference,

  /// A calendar date, written `yyyy-mm-dd`. Day-first dates (`31/03/2026`)
  /// and Excel date numbers are accepted on import.
  date,
}

/// One column of a dataset.
final class FieldSpec extends Equatable {
  /// Creates a field.
  const FieldSpec({
    required this.key,
    required this.label,
    required this.kind,
    this.required = false,
    this.clearable = false,
    this.technical = false,
    this.importable = true,
    this.aliases = const [],
    this.example = '',
    this.help = '',
  });

  /// Stable column name used in files (`snake_case`).
  final String key;

  /// Name shown to the user.
  final String label;

  /// Value kind.
  final FieldKind kind;

  /// Whether a new record cannot be created without it.
  final bool required;

  /// Whether the value can be removed by importing `[clear]`.
  final bool clearable;

  /// A protected technical column (the record id): always written to exports
  /// meant for re-import, never shown as a choice.
  final bool technical;

  /// `false` for figures this import must never change (balances...). They
  /// can be exported for reference and are ignored on import.
  final bool importable;

  /// Other header names that map to this field.
  final List<String> aliases;

  /// Example value for templates.
  final String example;

  /// Short explanation for templates and the mapping screen.
  final String help;

  @override
  List<Object?> get props => [
    key,
    label,
    kind,
    required,
    clearable,
    technical,
    importable,
    aliases,
    example,
    help,
  ];
}

/// The import / export contract of one dataset.
final class DatasetSpec extends Equatable {
  /// Creates a contract.
  const DatasetSpec({
    required this.id,
    required this.label,
    required this.description,
    required this.fields,
    required this.titleField,
    this.matchKeyFields = const [],
    this.dependsOn = const [],
    this.schemaVersion = 1,
    this.exportOnly = false,
  });

  /// Datasets that can be exported but never imported (transactions: they
  /// are financial records, not master data).
  final bool exportOnly;

  /// Stable dataset id (`products`).
  final String id;

  /// Display name.
  final String label;

  /// One-line description.
  final String description;

  /// All fields, in file order.
  final List<FieldSpec> fields;

  /// The field shown as the record's title.
  final String titleField;

  /// Business keys that identify a record besides its id (for example
  /// `sku`). A row matches an existing record by id first, then by these.
  final List<String> matchKeyFields;

  /// Datasets whose records this one refers to; they should be imported
  /// first.
  final List<String> dependsOn;

  /// Version of this file layout, written into templates.
  final int schemaVersion;

  /// The field with [key], or `null`.
  FieldSpec? field(String key) {
    for (final f in fields) {
      if (f.key == key) {
        return f;
      }
    }
    return null;
  }

  @override
  List<Object?> get props => [
    id,
    label,
    description,
    fields,
    titleField,
    matchKeyFields,
    dependsOn,
    schemaVersion,
    exportOnly,
  ];
}
