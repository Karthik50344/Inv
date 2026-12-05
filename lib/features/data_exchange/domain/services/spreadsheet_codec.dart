import 'dart:typed_data';

import 'package:inventrix/core/result/result.dart';
import 'package:inventrix/features/data_exchange/domain/entities/tabular_data.dart';

/// Reads and writes workbooks and ZIP packages. The implementation lives in
/// the data layer; the domain only depends on this port.
abstract interface class SpreadsheetCodec {
  /// Whether [bytes] look like a ZIP container (checked by content, never by
  /// the file extension).
  bool looksLikeZip(Uint8List bytes);

  /// Reads every sheet of an XLSX workbook. Formulas are never evaluated and
  /// macros are refused.
  Result<List<TabularData>> readWorkbook(Uint8List bytes);

  /// Writes [sheets] as one workbook.
  Uint8List writeWorkbook(List<TabularData> sheets);

  /// Reads the files of a ZIP (paths are checked, sizes are limited).
  Result<Map<String, Uint8List>> readZip(Uint8List bytes);

  /// Writes a ZIP of [files].
  Uint8List writeZip(Map<String, Uint8List> files);
}
