import 'dart:typed_data';

/// A file chosen by the user.
final class PickedFile {
  /// Creates a picked file.
  const PickedFile({required this.name, required this.bytes});

  /// The file name.
  final String name;

  /// The content.
  final Uint8List bytes;
}

/// Platform file handling (picker, share sheet, "save as"), kept behind a
/// port so the wizards can be tested.
abstract interface class DataFileGateway {
  /// Lets the user choose a CSV, XLSX or ZIP file; `null` when cancelled.
  Future<PickedFile?> pickImportFile();

  /// Hands a file to the user: the share sheet when [share] is true, else a
  /// "save as" dialog. Returns whether the user completed it.
  Future<bool> deliver({
    required String fileName,
    required Uint8List bytes,
    required String mimeType,
    required bool share,
  });
}
