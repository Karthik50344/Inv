import 'package:inventrix/features/data_exchange/domain/entities/data_record.dart';
import 'package:inventrix/features/data_exchange/domain/entities/export_models.dart';

/// Applies the record filters of an [ExportSelection].
abstract final class RecordFilter {
  /// The records of [records] that match [selection]'s ids, status and text.
  static List<DataRecord> apply(
    List<DataRecord> records,
    ExportSelection selection,
  ) {
    final needle = selection.query.trim().toLowerCase();
    return [
      for (final r in records)
        if ((selection.ids == null || selection.ids!.contains(r.id)) &&
            switch (selection.status) {
              RecordStatus.all => true,
              RecordStatus.active => !r.archived,
              RecordStatus.archived => r.archived,
            } &&
            (needle.isEmpty ||
                r.values.values.any((v) => v.toLowerCase().contains(needle))))
          r,
    ];
  }
}
