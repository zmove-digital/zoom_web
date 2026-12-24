import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

Future<void> exportPlatformFile(
  List<int> bytes,
  String filename,
  String mimeType, {
  String? subject,
  String? text,
}) async {
  final Directory dir = await getTemporaryDirectory();
  final File file = File('${dir.path}${Platform.pathSeparator}$filename');
  await file.writeAsBytes(bytes, flush: true);
  try {
    await Share.shareXFiles(
      <XFile>[XFile(file.path, mimeType: mimeType)],
      subject: subject,
      text: text,
    );
  } catch (_) {
    if (text != null && text.isNotEmpty) {
      await Share.share(text, subject: subject);
    }
  }
}
