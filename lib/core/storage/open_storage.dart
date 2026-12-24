import 'storage_service.dart';

import 'open_storage_io.dart' if (dart.library.html) 'open_storage_web.dart';

/// Opens the platform-appropriate local storage.
Future<StorageService> openStorage() => openPlatformStorage();
