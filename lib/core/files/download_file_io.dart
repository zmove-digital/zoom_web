import 'dart:io';

import 'package:path_provider/path_provider.dart';

Future<void> downloadPlatformBytes(
  List<int> bytes,
  String filename,
  String mimeType,
) async {
  final Directory dir = await getApplicationSupportDirectory();
  if (!await dir.exists()) await dir.create(recursive: true);
  final File file = File('${dir.path}${Platform.pathSeparator}$filename');
  await file.writeAsBytes(bytes, flush: true);
}
