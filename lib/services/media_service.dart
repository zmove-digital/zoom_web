import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';

import '../core/files/platform_file.dart';

class MediaService {
  final ImagePicker _picker = ImagePicker();

  Future<String?> pickImage({bool fromCamera = false}) async {
    final XFile? picked = await _picker.pickImage(
      source: fromCamera ? ImageSource.camera : ImageSource.gallery,
      maxWidth: 1920,
      maxHeight: 1920,
      imageQuality: 85,
    );
    if (picked == null) return null;
    if (kIsWeb) {
      final Uint8List bytes = await picked.readAsBytes();
      final String mime = picked.mimeType ?? 'image/jpeg';
      return 'data:$mime;base64,${base64Encode(bytes)}';
    }
    return copyToAppDir(picked.path, 'bg');
  }

  Future<String?> pickSound() async {
    final FilePickerResult? result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: <String>['mp3', 'wav', 'ogg', 'm4a', 'aac'],
      withData: kIsWeb,
    );
    if (result == null || result.files.isEmpty) return null;
    final PlatformFile picked = result.files.single;
    if (kIsWeb) {
      final Uint8List? bytes = picked.bytes;
      if (bytes == null) return null;
      final String mime =
          picked.extension == 'wav'
              ? 'audio/wav'
              : picked.extension == 'ogg'
              ? 'audio/ogg'
              : picked.extension == 'm4a'
              ? 'audio/mp4'
              : 'audio/mpeg';
      return 'data:$mime;base64,${base64Encode(bytes)}';
    }
    final String? path = picked.path;
    if (path == null) return null;
    return copyToAppDir(path, 'snd');
  }

  Future<void> deleteFile(String? path) async {
    if (path == null || path.isEmpty || kIsWeb) return;
    await deleteAppFile(path);
  }
}
