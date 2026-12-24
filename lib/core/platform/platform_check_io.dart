import 'dart:io';

bool get platformIsNotificationPlatform =>
    Platform.isAndroid || Platform.isIOS || Platform.isMacOS;
