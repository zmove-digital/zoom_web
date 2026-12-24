import 'local_database_web.dart';
import 'storage_service.dart';

Future<StorageService> openPlatformStorage() => LocalDatabaseWeb.open();
