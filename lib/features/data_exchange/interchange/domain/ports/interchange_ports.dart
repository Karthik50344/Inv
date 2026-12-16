import 'package:inventrix/features/data_exchange/interchange/domain/package/package_models.dart';
import 'package:inventrix/features/data_exchange/interchange/domain/schema/interchange_modules.dart';

/// Currency facts the exporter writes into the manifest.
final class CurrencyInfo {
  /// Creates the info.
  const CurrencyInfo(this.code, this.decimalPlaces);

  /// ISO code.
  final String code;

  /// Decimal places of money in tables without their own.
  final int decimalPlaces;
}

/// Reads stored rows for export.
abstract interface class InterchangeReader {
  /// The configured currency.
  Future<CurrencyInfo> currency();

  /// Number of rows of [sheet].
  Future<int> countRows(SheetDef sheet);

  /// A page of rows of [sheet], keyed by SQL column name, with the stored
  /// types (`String`, `int`, `null`). Booleans are stored as 0 / 1.
  Future<List<Map<String, Object?>>> readPage(
    SheetDef sheet, {
    required int limit,
    required int offset,
  });
}

/// What already exists in the database, for validating an import.
abstract interface class ExistingData {
  /// Primary keys of [table] (single column primary keys are joined with
  /// `\u0001` when composite).
  Future<Set<String>> primaryKeys(String table);

  /// Existing values of a unique column combination, mapped to the primary
  /// key of the row that holds them. Rows where a column is NULL are
  /// skipped. [lowerCase] compares case-insensitively; [onlyWhereNull] and
  /// [onlyWhereTrue] restrict to rows where that column is NULL / 1.
  Future<Map<String, String>> uniqueValues(
    String table,
    List<String> columns, {
    bool lowerCase = false,
    String? onlyWhereNull,
    String? onlyWhereTrue,
  });

  /// The configured currency.
  Future<CurrencyInfo> currency();
}

/// Writes imported rows. Implementations restore historical records exactly
/// as given and never run posting, stock or payment side effects.
abstract interface class InterchangeWriter {
  /// Runs [body] in one database transaction; any exception rolls back
  /// everything written inside.
  Future<T> inTransaction<T>(Future<T> Function() body);

  /// Writes [rows] of [sheet]. [existing] are the primary keys already in
  /// the database. In [ImportMode.insertNew] existing rows are left alone;
  /// in [ImportMode.upsert] master data rows are updated.
  Future<TableOutcome> writeRows(
    ModuleDef module,
    SheetDef sheet,
    List<ImportRow> rows,
    ImportMode mode,
    Set<String> existing,
  );

  /// Called once after the last sheet of [module] was written, still inside
  /// the transaction (finishes document states, for example).
  Future<void> finishModule(ModuleDef module);
}
