import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';

import 'api.dart';

/// Native system dialogs; no automatic upload, broad storage permission or
/// app-owned report cache. Read only the explicitly selected archive.
class PickedArchive {
  const PickedArchive(this.name, this.bytes);
  final String name;
  final Uint8List bytes;
}

class NativeFiles {
  const NativeFiles();

  Future<PickedArchive?> pickArchive() async {
    final file = await FilePicker.pickFile(
      dialogTitle: 'Choose your project ZIP',
      type: FileType.custom,
      allowedExtensions: ['zip'],
    );
    if (file == null) return null;
    final length = await file.length();
    if (length != null && length > DevGuardApi.maxArchive) {
      throw const ApiFailure(413, 'ZIP archives must be 15 MiB or smaller.');
    }
    final builder = BytesBuilder(copy: false);
    final deadline = Stopwatch()..start();
    await for (final chunk in file.readAsByteStream().timeout(const Duration(seconds: 20))) {
      if (builder.length + chunk.length > DevGuardApi.maxArchive ||
          deadline.elapsed > const Duration(seconds: 60)) {
        throw const ApiFailure(413, 'The archive exceeded the size or read-time limit.');
      }
      builder.add(chunk);
    }
    final bytes = builder.takeBytes();
    DevGuardApi.validateArchive(file.name, bytes);
    return PickedArchive(file.name, bytes);
  }

  Future<bool> saveReport(String id, Uint8List bytes) async {
    final saved = await FilePicker.saveFile(
      fileName: 'devguard-$id.pdf',
      bytes: bytes,
      mimeType: 'application/pdf',
      dialogTitle: 'Save your DevGuard report',
    );
    return saved != null;
  }
}
