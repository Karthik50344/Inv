import 'package:inventrix/features/data_exchange/domain/entities/dataset_spec.dart';
import 'package:inventrix/features/data_exchange/domain/entities/import_models.dart';

/// Matches the header names of a file to the fields of a dataset.
abstract final class HeaderMatcher {
  /// Lower-case letters and digits only: `Product Name` == `product_name`.
  static String normalize(String header) =>
      header.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');

  /// The automatic mapping: each recognised header feeds one field (the
  /// first matching column wins; a column is used once).
  static ColumnMapping autoMap(DatasetSpec spec, List<String> headers) {
    final used = <int>{};
    final map = <String, int>{};
    for (final field in spec.fields) {
      final names = {
        normalize(field.key),
        normalize(field.label),
        ...field.aliases.map(normalize),
      };
      for (var i = 0; i < headers.length; i++) {
        if (!used.contains(i) && names.contains(normalize(headers[i]))) {
          map[field.key] = i;
          used.add(i);
          break;
        }
      }
    }
    return ColumnMapping(map);
  }

  /// How well [headers] fit [spec]: the number of recognised fields.
  static int score(DatasetSpec spec, List<String> headers) =>
      autoMap(spec, headers).columns.length;
}
