import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:inventrix/features/data_exchange/domain/services/data_file_gateway.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

/// [DataFileGateway] with the system file picker, share sheet and save
/// dialog (the same plugins as backups and invoices).
final class PlatformDataFileGateway implements DataFileGateway {
  /// Creates the gateway.
  const PlatformDataFileGateway();

  @override
  Future<PickedFile?> pickImportFile() async {
    final result = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['csv', 'xlsx', 'zip'],
    );
    if (result.isEmpty) {
      return null;
    }
    final path = result.single.path;
    if (path == null) {
      return null;
    }
    final bytes = await File(path).readAsBytes();
    return PickedFile(name: p.basename(path), bytes: bytes);
  }

  @override
  Future<bool> deliver({
    required String fileName,
    required Uint8List bytes,
    required String mimeType,
    required bool share,
  }) async {
    if (share) {
      final folder = await getTemporaryDirectory();
      final file = File(p.join(folder.path, fileName));
      await file.writeAsBytes(bytes, flush: true);
      try {
        await SharePlus.instance.share(
          ShareParams(
            files: [XFile(file.path, mimeType: mimeType)],
            subject: fileName,
          ),
        );
        return true;
      } finally {
        // The temporary copy is not kept.
        if (await file.exists()) {
          await file.delete();
        }
      }
    }
    final saved = await FilePicker.saveFile(
      dialogTitle: 'Save file',
      fileName: fileName,
      bytes: bytes,
      type: FileType.custom,
      allowedExtensions: [fileName.split('.').last],
    );
    return saved != null;
  }
}
