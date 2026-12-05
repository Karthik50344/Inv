import 'dart:typed_data';

import 'package:inventrix/core/errors/failure.dart';
import 'package:inventrix/core/result/result.dart';
import 'package:inventrix/features/data_exchange/domain/entities/dataset_spec.dart';
import 'package:inventrix/features/data_exchange/domain/entities/export_models.dart';
import 'package:inventrix/features/data_exchange/domain/entities/tabular_data.dart';
import 'package:inventrix/features/data_exchange/domain/services/csv_codec.dart';
import 'package:inventrix/features/data_exchange/domain/services/dataset_registry.dart';
import 'package:inventrix/features/data_exchange/domain/services/spreadsheet_codec.dart';

/// A blank import template for a dataset: the exact headers (header row
/// only, so importing the untouched template changes nothing) and a guide
/// listing every field, whether it is required, its type, an example, how
/// references work and the template version.
final class BuildTemplate {
  /// Creates the use case.
  const BuildTemplate({
    required DatasetRegistry registry,
    required SpreadsheetCodec codec,
  }) : _registry = registry,
       _codec = codec;

  final DatasetRegistry _registry;
  final SpreadsheetCodec _codec;

  /// The importable fields' headers of [spec] (id first).
  static List<FieldSpec> templateFields(DatasetSpec spec) => [
    for (final f in spec.fields)
      if (f.technical || f.importable) f,
  ];

  /// The guide table.
  static TabularData guide(DatasetSpec spec) => TabularData(
    name: 'Guide',
    headers: const [
      'column',
      'name',
      'required',
      'type',
      'example',
      'how_to_fill',
    ],
    rows: [
      for (final f in templateFields(spec))
        [
          f.key,
          f.label,
          f.required ? 'yes' : 'no',
          f.kind.name,
          f.example,
          [
            f.help,
            if (f.clearable) 'Write [clear] to remove an existing value.',
            if (f.kind == FieldKind.reference)
              'Refers to another record by its name/symbol, never an id.',
          ].where((s) => s.isNotEmpty).join(' '),
        ],
      [
        '',
        'Template dataset',
        '',
        '',
        spec.id,
        'Written by Inventrix; do not change.',
      ],
      [
        '',
        'Template version',
        '',
        '',
        '${spec.schemaVersion}',
        'An empty cell on an existing record keeps its value. A column you '
            'delete from the file is never touched.',
      ],
    ],
  );

  /// Builds the template of dataset [datasetId].
  Result<(String fileName, String mime, Uint8List bytes)> call(
    String datasetId,
    ExportFormat format,
  ) {
    final adapter = _registry.byId(datasetId);
    if (adapter == null || adapter.spec.exportOnly) {
      return const Result.failure(
        ValidationFailure('There is no import template for this dataset.'),
      );
    }
    final spec = adapter.spec;
    final template = TabularData(
      name: 'Template',
      headers: [for (final f in templateFields(spec)) f.key],
      rows: const [],
    );
    if (format == ExportFormat.xlsx) {
      return Result.success((
        '${spec.id}_template_v${spec.schemaVersion}.xlsx',
        'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
        _codec.writeWorkbook([template, guide(spec)]),
      ));
    }
    return Result.success((
      '${spec.id}_template_v${spec.schemaVersion}.zip',
      'application/zip',
      _codec.writeZip({
        '${spec.id}.csv': CsvCodec.encode(template),
        '${spec.id}_guide.csv': CsvCodec.encode(guide(spec)),
      }),
    ));
  }
}
