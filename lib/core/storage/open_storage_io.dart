import '../../data/storage/local_database.dart';
import 'storage_service.dart';

Future<StorageService> openPlatformStorage() => LocalDatabase.open();
