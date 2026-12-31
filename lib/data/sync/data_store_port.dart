import '../../core/constants.dart';
import 'user_data_store.dart';

/// Porta usada pelos controllers.
///
/// Modo Supabase puro: lê/escreve no [UserDataStore] por usuário autenticado.
/// Modo memória: apenas para testes.
class DataStorePort {
  DataStorePort.synced(this._store) : _memory = null;
  DataStorePort.memory([Map<String, dynamic>? seed])
      : _store = null,
        _memory = <String, dynamic>{
          ...?seed,
        };

  final UserDataStore? _store;
  final Map<String, dynamic>? _memory;

  bool get isSynced => _store != null;
  UserDataStore? get store => _store;

  /// Só permite escrita automática (defaults/migrações) quando o snapshot do
  /// usuário autenticado já foi carregado por completo, ou em modo memória.
  bool get canWrite {
    final UserDataStore? store = _store;
    if (store == null) return true;
    return store.isBound && store.hasLoadedSnapshot && !store.loading;
  }

  List<Map<String, dynamic>> listOf(String key) {
    final UserDataStore? store = _store;
    if (store != null) {
      if (store.isBound && _isSyncedCollection(key)) {
        return store.items(key);
      }
      if (_isSyncedCollection(key)) return const <Map<String, dynamic>>[];
      return const <Map<String, dynamic>>[];
    }
    final Object? value = _memory?[key];
    if (value is List) {
      return value
          .whereType<Map<dynamic, dynamic>>()
          .map((Map<dynamic, dynamic> e) => e.cast<String, dynamic>())
          .toList();
    }
    return const <Map<String, dynamic>>[];
  }

  Map<String, dynamic> mapOf(String key) {
    final UserDataStore? store = _store;
    if (store != null) {
      if (store.isBound && key == DbKeys.settings) {
        return store.settingsMap();
      }
      if (key == DbKeys.settings) return const <String, dynamic>{};
      return const <String, dynamic>{};
    }
    final Object? value = _memory?[key];
    if (value is Map) return value.cast<String, dynamic>();
    return const <String, dynamic>{};
  }

  Future<void> setList(String key, List<Map<String, dynamic>> value) async {
    final UserDataStore? store = _store;
    if (store != null) {
      if (!_isSyncedCollection(key)) return;
      _requireUser(store);
      await store.upsertAll(key, value);
      return;
    }
    _memory![key] = value
        .map((Map<String, dynamic> e) => Map<String, dynamic>.from(e))
        .toList();
  }

  /// Persiste lista calculando remoções (necessário para deletes no Supabase).
  Future<void> setListDiff(
    String key,
    List<Map<String, dynamic>> value, {
    required Set<String> previousIds,
  }) async {
    final UserDataStore? store = _store;
    if (store != null) {
      if (!_isSyncedCollection(key)) return;
      _requireUser(store);
      final Set<String> nextIds = value
          .map((Map<String, dynamic> e) => e['id'] as String? ?? '')
          .where((String id) => id.isNotEmpty)
          .toSet();
      final List<String> deleted = previousIds.difference(nextIds).toList();
      await store.upsertAll(key, value, deletedIds: deleted);
      return;
    }
    _memory![key] = value
        .map((Map<String, dynamic> e) => Map<String, dynamic>.from(e))
        .toList();
  }

  /// Substitui uma coleção inteira, removendo do servidor os IDs conhecidos
  /// que não fazem mais parte do novo conjunto.
  Future<void> replaceCollection(
    String key,
    List<Map<String, dynamic>> value,
  ) async {
    final UserDataStore? store = _store;
    if (store != null) {
      if (!_isSyncedCollection(key)) return;
      _requireUser(store);
      await store.replaceCollection(key, value);
      return;
    }
    _memory![key] = value
        .map((Map<String, dynamic> e) => Map<String, dynamic>.from(e))
        .toList();
  }

  Future<void> setMap(String key, Map<String, dynamic> value) async {
    final UserDataStore? store = _store;
    if (store != null) {
      if (key != DbKeys.settings) return;
      _requireUser(store);
      await store.saveSettings(value);
      return;
    }
    _memory![key] = Map<String, dynamic>.from(value);
  }

  Map<String, dynamic> snapshot() {
    final Map<String, dynamic> out = <String, dynamic>{
      'meta': <String, dynamic>{'schemaVersion': 1},
      DbKeys.settings: mapOf(DbKeys.settings),
    };
    for (final String key in <String>[
      DbKeys.accounts,
      DbKeys.categories,
      DbKeys.budgets,
      DbKeys.goals,
      DbKeys.transactions,
      DbKeys.agenda,
      DbKeys.reminders,
    ]) {
      out[key] = listOf(key);
    }
    return out;
  }

  Future<void> restoreSnapshot(Map<String, dynamic> data) async {
    final UserDataStore? store = _store;
    if (store != null) {
      _requireUser(store);
      for (final String key in <String>[
        DbKeys.accounts,
        DbKeys.categories,
        DbKeys.budgets,
        DbKeys.goals,
        DbKeys.transactions,
        DbKeys.agenda,
        DbKeys.reminders,
      ]) {
        final Object? value = data[key];
        if (value is List) {
          final List<Map<String, dynamic>> items = value
              .whereType<Map<dynamic, dynamic>>()
              .map((Map<dynamic, dynamic> e) => e.cast<String, dynamic>())
              .toList();
          await store.replaceCollection(key, items);
        }
      }
      final Object? settings = data[DbKeys.settings];
      if (settings is Map) {
        await store.saveSettings(settings.cast<String, dynamic>());
      }
      return;
    }
    _memory!
      ..clear()
      ..addAll(data.map((String k, dynamic v) => MapEntry(k, v)));
  }

  void _requireUser(UserDataStore store) {
    if (!store.isBound) {
      throw StateError('Nenhum usuário autenticado para salvar dados.');
    }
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
