/// How a stored value is written to and read from an exchange file.
enum ColumnKind {
  /// Free text or an identifier. Always written as a text cell, so leading
  /// zeros, GSTIN, SKU, barcode and phone numbers survive.
  text,

  /// A whole number written as is (counts, line numbers, discount values).
  integer,

  /// `true` / `false`.
  boolean,

  /// Money stored as integer minor units, written as an exact decimal with
  /// the document's `decimal_places` (or the package currency's).
  money,

  /// A quantity stored in thousandths, written with exactly 3 decimals.
  quantity,

  /// A rate stored in basis points, written as a percentage with exactly 2
  /// decimals (`1800` -> `18.00`).
  percent,

  /// A calendar day stored as UTC-midnight epoch milliseconds, written
  /// `yyyy-mm-dd`. A value that is not at midnight is written as a full
  /// timestamp, so nothing is ever shifted or truncated.
  date,

  /// A moment stored as epoch milliseconds, written as ISO 8601 UTC with
  /// milliseconds (`2026-12-09T10:20:30.123Z`).
  timestamp,
}

/// One column of a table, with the rules the importer checks before writing.
final class ColumnDef {
  /// Creates a column definition.
  const ColumnDef(
    this.name,
    this.kind, {
    this.nullable = false,
    this.ref,
    this.min,
    this.max,
    this.allowed,
  });

  /// SQL column name (see [header] for the name used in files).
  final String name;

  /// Value kind.
  final ColumnKind kind;

  /// Whether the column may be NULL.
  final bool nullable;

  /// Table this column refers to (its primary key), if it is a foreign key.
  final String? ref;

  /// Smallest accepted stored value (integer-like kinds).
  final int? min;

  /// Largest accepted stored value (integer-like kinds).
  final int? max;

  /// Accepted text values (enumerations enforced by a CHECK constraint).
  final Set<String>? allowed;

  /// The column name in files. Money, quantity and rate columns drop their
  /// storage suffix, because the file holds decimals, not minor units:
  /// `selling_price_minor` -> `selling_price`, `quantity_milli` ->
  /// `quantity`, `tax_rate_bp` -> `tax_rate_percent`.
  String get header {
    switch (kind) {
      case ColumnKind.money:
        return name
            .replaceFirst('_minor_snapshot', '_snapshot')
            .replaceFirst(RegExp(r'_minor$'), '');
      case ColumnKind.quantity:
        return name.replaceFirst(RegExp(r'_milli$'), '');
      case ColumnKind.percent:
        return name == 'rate_basis_points'
            ? 'rate_percent'
            : name.replaceFirst(RegExp(r'_(bp|basis_points)$'), '_percent');
      default:
        return name;
    }
  }
}

/// One database table as the interchange engine sees it.
final class TableDef {
  /// Creates a table definition.
  const TableDef({
    required this.name,
    required this.primaryKey,
    required this.columns,
    this.uniqueKeys = const [],
  });

  /// SQL table name.
  final String name;

  /// Primary key columns.
  final List<String> primaryKey;

  /// All columns in file order.
  final List<ColumnDef> columns;

  /// Unique column combinations besides the primary key.
  final List<List<String>> uniqueKeys;

  /// The column whose file header is [header], or `null`.
  ColumnDef? columnByHeader(String header) {
    for (final c in columns) {
      if (c.header == header) {
        return c;
      }
    }
    return null;
  }

  /// The column named [name] (SQL name), or `null`.
  ColumnDef? column(String name) {
    for (final c in columns) {
      if (c.name == name) {
        return c;
      }
    }
    return null;
  }

  /// Column holding the decimal places of the row's money values, or `null`
  /// when the package currency applies.
  String? get scaleColumn => name != 'units' && column('decimal_places') != null
      ? 'decimal_places'
      : null;

  /// Foreign keys: column name to referenced table.
  Map<String, String> get foreignKeys => {
    for (final c in columns)
      if (c.ref != null) c.name: c.ref!,
  };
}
