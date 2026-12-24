/// Platform-agnostic local JSON document store.
///
/// All financial data stays on the user's device. Mobile/desktop uses a JSON
/// file in the application support directory; Web uses IndexedDB.
abstract class StorageService {
  static const int schemaVersion = 1;

  Map<String, dynamic> get raw;

  List<Map<String, dynamic>> listOf(String key);
  void setList(String key, List<Map<String, dynamic>> value);

  Map<String, dynamic> mapOf(String key);
  void setMap(String key, Map<String, dynamic> value);

  void replaceAll(Map<String, dynamic> data);
  Map<String, dynamic> snapshot();

  void scheduleSave();
  Future<void> flush();
}
