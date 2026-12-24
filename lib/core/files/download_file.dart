import 'download_file_io.dart' if (dart.library.html) 'download_file_web.dart';

/// Baixa bytes para o dispositivo do usuário (arquivo no mobile/desktop,
/// download via Blob no navegador).
Future<void> downloadBytes(List<int> bytes, String filename, String mimeType) =>
    downloadPlatformBytes(bytes, filename, mimeType);
