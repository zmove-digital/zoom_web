import 'export_file_io.dart' if (dart.library.html) 'export_file_web.dart';

/// Exporta um arquivo gerado pelo app: compartilha no mobile/desktop e baixa
/// via Blob no navegador.
Future<void> exportFile(
  List<int> bytes,
  String filename,
  String mimeType, {
  String? subject,
  String? text,
}) =>
    exportPlatformFile(bytes, filename, mimeType, subject: subject, text: text);
