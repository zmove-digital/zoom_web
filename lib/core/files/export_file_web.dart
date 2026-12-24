import 'download_file_web.dart';

Future<void> exportPlatformFile(
  List<int> bytes,
  String filename,
  String mimeType, {
  String? subject,
  String? text,
}) => downloadPlatformBytes(bytes, filename, mimeType);
