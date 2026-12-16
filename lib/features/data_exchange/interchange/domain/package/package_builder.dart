import 'dart:convert';
import 'dart:typed_data';

import 'package:inventrix/features/data_exchange/domain/entities/export_models.dart';
import 'package:inventrix/features/data_exchange/domain/entities/tabular_data.dart';
import 'package:inventrix/features/data_exchange/domain/services/csv_codec.dart';
import 'package:inventrix/features/data_exchange/domain/services/spreadsheet_codec.dart';
import 'package:inventrix/features/data_exchange/interchange/domain/codec/value_codec.dart';
import 'package:inventrix/features/data_exchange/interchange/domain/package/manifest.dart';
import 'package:inventrix/features/data_exchange/interchange/domain/ports/interchange_ports.dart';
import 'package:inventrix/features/data_exchange/interchange/domain/schema/interchange_modules.dart';

/// Runs CPU-heavy work (zip / XML encoding and decoding). The app passes a
/// runner that moves it to a background isolate; tests run it inline.
typedef HeavyRunner = Future<T> Function<T>(T Function() job);

/// Runs [job] right away on the calling isolate.
Future<T> runInline<T>(T Function() job) async => job();

/// A finished module export.
final class ModulePackage {
  /// Creates the result.
  const ModulePackage({
    required this.fileName,
    required this.bytes,
    required this.mimeType,
    required this.counts,
    required this.manifest,
  });

  /// Suggested file name.
  final String fileName;

  /// File content.
  final Uint8List bytes;

  /// MIME type.
  final String mimeType;

  /// Rows per sheet.
  final Map<String, int> counts;

  /// The manifest that was written into the file.
  final PackageManifest manifest;

  /// Rows in all sheets.
  int get totalRows => counts.values.fold(0, (a, b) => a + b);
}

/// Thrown when the user cancels an export.
final class ExportCancelled implements Exception {
  /// Creates the signal.
  const ExportCancelled();
}

/// Builds the complete export package of one module: every field of every
/// related dataset, with the stored types preserved.
final class PackageBuilder {
  /// Creates the builder.
  const PackageBuilder({
    required this.reader,
    required this.codec,
    this.pageSize = 2000,
    this.appVersion = '',
    this.heavy = runInline,
  });

  /// Source of stored rows.
  final InterchangeReader reader;

  /// Workbook and ZIP writer.
  final SpreadsheetCodec codec;

  /// Rows read from the database at a time.
  final int pageSize;

  /// Written into the manifest.
  final String appVersion;

  /// Runs the file encoding off the UI isolate.
  final HeavyRunner heavy;

  /// Builds the package of [module] as [format]. [onProgress] gets a value
  /// from 0 to 1; [isCancelled] is polled between pages.
  Future<ModulePackage> build(
    ModuleDef module,
    ExportFormat format, {
    required DateTime now,
    void Function(double progress, String message)? onProgress,
    bool Function()? isCancelled,
    bool template = false,
  }) async {
    final currency = await reader.currency();
    final totals = <String, int>{};
    var grand = 0;
    for (final s in module.sheets) {
      final n = template ? 0 : await reader.countRows(s);
      totals[s.sheet] = n;
      grand += n;
    }
    var done = 0;
    final tables = <TabularData>[];
    for (final sheet in module.sheets) {
      final def = sheet.def;
      final rows = <List<String>>[];
      var offset = 0;
      while (true) {
        if (isCancelled?.call() ?? false) {
          throw const ExportCancelled();
        }
        final page = template
            ? const <Map<String, Object?>>[]
            : await reader.readPage(sheet, limit: pageSize, offset: offset);
        for (final raw in page) {
          final scaleCol = def.scaleColumn;
          final scaleValue = scaleCol == null ? null : raw[scaleCol];
          final scale = scaleValue is int ? scaleValue : currency.decimalPlaces;
          rows.add([
            for (final c in def.columns)
              ValueCodec.encode(c, raw[c.name], moneyScale: scale).text,
          ]);
        }
        offset += page.length;
        done += page.length;
        onProgress?.call(
          grand == 0 ? 1 : done / grand * 0.9,
          'Reading ${sheet.sheet}',
        );
        if (page.length < pageSize) {
          break;
        }
      }
      tables.add(
        TabularData(
          name: sheet.sheet,
          headers: [for (final c in def.columns) c.header],
          rows: rows,
          numericColumns: {
            for (var i = 0; i < def.columns.length; i++)
              if (isNumericKind(def.columns[i].kind)) i,
          },
        ),
      );
      totals[sheet.sheet] = rows.length;
    }
    final manifest = PackageManifest.forExport(
      module: module,
      exportedAt: now,
      rowCounts: totals,
      currencyCode: currency.code,
      currencyDecimalPlaces: currency.decimalPlaces,
      appVersion: appVersion,
      format: format == ExportFormat.xlsx ? 'xlsx' : 'csv-zip',
      template: template,
    );
    onProgress?.call(0.95, 'Writing the file');
    final stamp = _stamp(now);
    final base =
        'Inventrix_${module.label.replaceAll(' ', '_')}_'
        '${template ? 'Template' : 'Export'}_$stamp';
    if (format == ExportFormat.xlsx) {
      final meta = TabularData(
        name: PackageManifest.metaSheet,
        headers: const ['key', 'value'],
        rows: [
          for (final e in manifest.entries.entries) [e.key, e.value],
        ],
      );
      final all = [...tables, meta];
      final c = codec;
      final bytes = await heavy(() => c.writeWorkbook(all));
      return ModulePackage(
        fileName: '$base.xlsx',
        bytes: bytes,
        mimeType:
            'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
        counts: totals,
        manifest: manifest,
      );
    }
    final json = manifest.toJson();
    final c = codec;
    final zip = await heavy(() {
      final files = <String, Uint8List>{
        PackageManifest.manifestFile: Uint8List.fromList(utf8.encode(json)),
        for (final t in tables) '${t.name}.csv': CsvCodec.encode(t),
      };
      return c.writeZip(files);
    });
    return ModulePackage(
      fileName: '$base.zip',
      bytes: zip,
      mimeType: 'application/zip',
      counts: totals,
      manifest: manifest,
    );
  }

  static String _stamp(DateTime t) {
    final u = t.toUtc();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${u.year}${two(u.month)}${two(u.day)}_${two(u.hour)}${two(u.minute)}';
  }
}
