import 'platform_check_io.dart'
    if (dart.library.html) 'platform_check_web.dart';

/// True em Android, iOS e macOS (plataformas com notificações locais).
bool get isNotificationPlatform => platformIsNotificationPlatform;
