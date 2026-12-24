import 'dart:io';

import 'package:path_provider/path_provider.dart';

Future<String?> platformCopyToAppDir(String sourcePath, String prefix) async {
  final File source = File(sourcePath);
  final Directory dir = await getApplicationSupportDirectory();
  final Directory media = Directory(
    '${dir.path}${Platform.pathSeparator}media',
  );
  if (!await media.exists()) {
    await media.create(recursive: true);
  }
  final String ext = sourcePath.split('.').last;
  final String name = '${prefix}_${DateTime.now().millisecondsSinceEpoch}.$ext';
  final File dest = File('${media.path}${Platform.pathSeparator}$name');
  await source.copy(dest.path);
  return dest.path;
}

Future<void> platformDeleteAppFile(String path) async {
  try {
    final File file = File(path);
    if (await file.exists()) await file.delete();
  } catch (_) {}
}

Future<String?> platformReadTextFile(String path) async {
  try {
    return await File(path).readAsString();
  } catch (_) {
    return null;
  }
}
