import 'platform_file_io.dart' if (dart.library.html) 'platform_file_web.dart';

/// Copia um arquivo selecionado para a pasta de suporte do app e retorna o caminho.
Future<String?> copyToAppDir(String sourcePath, String prefix) =>
    platformCopyToAppDir(sourcePath, prefix);

/// Remove um arquivo do app, se existir.
Future<void> deleteAppFile(String path) => platformDeleteAppFile(path);

/// Lê um arquivo de texto selecionado pelo usuário (apenas mobile/desktop).
Future<String?> readPlatformTextFile(String path) => platformReadTextFile(path);
