import 'dart:convert';

import 'package:inventrix/features/data_exchange/interchange/domain/schema/interchange_modules.dart';

/// The description of a package: written into the `_meta` sheet of a
/// workbook and into `manifest.json` of a CSV ZIP, and checked on import.
///
/// It is a flat key / value map so both containers carry the same content.
final class PackageManifest {
  /// Creates a manifest from its flat [entries].
  const PackageManifest(this.entries);

  /// Name of the metadata sheet / file.
  static const String metaSheet = '_meta';

  /// Name of the ZIP manifest file.
  static const String manifestFile = 'manifest.json';

  /// Flat entries.
  final Map<String, String> entries;

  /// Builds the manifest of an export.
  factory PackageManifest.forExport({
    required ModuleDef module,
    required DateTime exportedAt,
    required Map<String, int> rowCounts,
    required String currencyCode,
    required int currencyDecimalPlaces,
    String appVersion = '',
    required String format,
    bool template = false,
  }) {
    final e = <String, String>{
      'application': 'Inventrix',
      'format': kInterchangeFormatId,
      'format_version': '$kInterchangeFormatVersion',
      'module': module.id,
      'module_label': module.label,
      'schema_version': '$kInterchangeSchemaVersion',
      'exported_at': exportedAt.toUtc().toIso8601String(),
      'app_version': appVersion,
      'file_format': format,
      if (template) 'template': 'true',
      'currency_code': currencyCode,
      'currency_decimal_places': '$currencyDecimalPlaces',
      'convention.money':
          'Decimal with the row decimal_places (or currency_decimal_places '
          'above when a table has none); no thousands separator; "." '
          'decimal point; exact, never rounded.',
      'convention.quantity': 'Decimal with exactly 3 places.',
      'convention.percent':
          'Rates in basis points are written as percent with 2 places '
          '(18.00 = 1800 bp).',
      'convention.date':
          'yyyy-mm-dd (UTC day); full timestamp if not midnight.',
      'convention.timestamp': 'ISO 8601 UTC with milliseconds.',
      'convention.boolean': 'true / false.',
      'convention.null': 'Empty cell = NULL; [empty] = empty text.',
      'convention.text':
          'Text that starts with = + - @ tab, CR or an apostrophe is '
          "prefixed with an apostrophe; a leading backslash is doubled.",
    };
    for (final s in module.sheets) {
      e['dataset.${s.sheet}'] =
          'table=${s.table};rows=${rowCounts[s.sheet] ?? 0}';
      for (final entry in s.def.foreignKeys.entries) {
        e['relationship.${s.sheet}.${entry.key}'] =
            '${s.sheet}.${s.def.column(entry.key)!.header} -> '
            '${entry.value}.id';
      }
    }
    return PackageManifest(e);
  }

  /// Parses `manifest.json`.
  static PackageManifest? fromJson(String json) {
    try {
      final data = jsonDecode(json);
      if (data is! Map) {
        return null;
      }
      return PackageManifest({
        for (final e in data.entries) '${e.key}': '${e.value}',
      });
    } on FormatException {
      return null;
    }
  }

  /// `manifest.json` content.
  String toJson() => const JsonEncoder.withIndent('  ').convert(entries);

  /// One entry.
  String? operator [](String key) => entries[key];

  /// Whether this looks like an Inventrix package at all.
  bool get isInventrix =>
      entries['format'] == kInterchangeFormatId &&
      entries['application'] == 'Inventrix';

  /// Whether this is an empty template: its row counts are not enforced.
  bool get isTemplate => entries['template'] == 'true';

  /// The module id.
  String? get moduleId => entries['module'];

  /// The schema version, or `null`.
  int? get schemaVersion => int.tryParse(entries['schema_version'] ?? '');

  /// The container format version, or `null`.
  int? get formatVersion => int.tryParse(entries['format_version'] ?? '');

  /// Decimal places of money in tables without their own.
  int? get currencyDecimalPlaces =>
      int.tryParse(entries['currency_decimal_places'] ?? '');

  /// Rows the exporter wrote to dataset [sheet], or `null`.
  int? declaredRows(String sheet) {
    final v = entries['dataset.$sheet'];
    if (v == null) {
      return null;
    }
    final m = RegExp(r'rows=(\d+)').firstMatch(v);
    return m == null ? null : int.parse(m.group(1)!);
  }

  /// The sheet names the exporter wrote.
  List<String> get declaredSheets => [
    for (final k in entries.keys)
      if (k.startsWith('dataset.')) k.substring('dataset.'.length),
  ];
}
