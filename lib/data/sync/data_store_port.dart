import '../../core/constants.dart';
import '../../core/storage/storage_service.dart';
import 'user_data_store.dart';

/// Porta usada pelos controllers.
///
/// - Modo local (legado/mobile sem sess?o): persiste no [StorageService].
/// - Modo sincronizado (Supabase): l?/escreve no [UserDataStore] por usu?rio.
class DataStorePort {
  DataStorePort.local(this._local) : _store = null;
  DataStorePort.synced(this._store) : _local = null;

  final StorageService? _local;
  UserDataStore? _store;

  bool get isSynced => _store != null;
  UserDataStore? get store => _store;

  void bindSyncedStore(UserDataStore? store) {
    _store = store;
  }

  List<Map<String, dynamic>> listOf(String key) {
    final UserDataStore? store = _store;
    if (store != null) {
      if (store.isBound && _isSyncedCollection(key)) {
        return store.items(key);
      }
      if (_isSyncedCollection(key)) {
        // Modo sincronizado sem usu?rio autenticado: nunca expor cache local.
        return const <Map<String, dynamic>>[];
      }
      // Chaves n?o sincronizadas (ex.: entitlement local) ficam locais.
      return _local?.listOf(key) ?? const <Map<String, dynamic>>[];
    }
    return _local?.listOf(key) ?? const <Map<String, dynamic>>[];
  }

  Map<String, dynamic> mapOf(String key) {
    final UserDataStore? store = _store;
    if (store != null) {
      if (store.isBound && key == DbKeys.settings) {
        return store.settingsMap();
      }
      if (key == DbKeys.settings) {
        // Sem usu?rio autenticado: defaults vazios (UI mostrar? onboarding/auth gate).
        return const <String, dynamic>{};
      }
      return _local?.mapOf(key) ?? const <String, dynamic>{};
    }
    return _local?.mapOf(key) ?? const <String, dynamic>{};
  }

  Future<void> setList(String key, List<Map<String, dynamic>> value) async {
    final UserDataStore? store = _store;
    if (store != null && _isSyncedCollection(key)) {
      if (!store.isBound) {
        throw StateError('Nenhum usu?rio autenticado para salvar dados.');
      }
      await store.upsertAll(key, value);
      return;
    }
    _local?.setList(key, value);
  }

  /// Persiste lista calculando remo??es (necess?rio para deletes no Supabase).
  Future<void> setListDiff(
    String key,
    List<Map<String, dynamic>> value, {
    required Set<String> previousIds,
  }) async {
    final UserDataStore? store = _store;
    if (store != null && _isSyncedCollection(key)) {
      if (!store.isBound) {
        throw StateError('Nenhum usu?rio autenticado para salvar dados.');
      }
      final Set<String> nextIds = value
          .map((Map<String, dynamic> e) => e['id'] as String? ?? '')
          .where((String id) => id.isNotEmpty)
          .toSet();
      final List<String> deleted = previousIds.difference(nextIds).toList();
      await store.upsertAll(key, value, deletedIds: deleted);
      return;
    }
    _local?.setList(key, value);
  }

  Future<void> setMap(String key, Map<String, dynamic> value) async {
    final UserDataStore? store = _store;
    if (store != null && key == DbKeys.settings) {
      if (!store.isBound) {
        throw StateError('Nenhum usu?rio autenticado para salvar dados.');
      }
      await store.saveSettings(value);
      return;
    }
    _local?.setMap(key, value);
  }

  bool _isSyncedCollection(String key) =>
      key == DbKeys.transactions ||
      key == DbKeys.categories ||
      key == DbKeys.accounts ||
      key == DbKeys.budgets ||
      key == DbKeys.goals ||
      key == DbKeys.agenda ||
      key == DbKeys.reminders;
}
