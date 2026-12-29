import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../core/constants.dart';
import '../../core/storage/storage_service.dart';
import '../models/app_settings.dart';
import '../remote/user_data_repository.dart';
import 'sync_models.dart';

/// Store local por usuário (cache + outbox) com sincronização no Supabase.
///
/// O Supabase é a fonte oficial. O cache local é apenas um espelho por
/// `auth.uid()` para abertura rápida/offline. Nenhuma alteração é considerada
/// salva até confirmação do servidor.
class UserDataStore extends ChangeNotifier {
  UserDataStore({
    required StorageService local,
    required UserDataRepository remote,
  })  : _local = local,
        _remote = remote;

  final StorageService _local;
  final UserDataRepository _remote;

  String? _userId;
  String? _lastLoadedUserId;
  bool _loading = false;
  bool _migratingLocal = false;
  bool _disposed = false;
  SyncState _syncState = const SyncState();
  Future<void> _syncQueue = Future<void>.value();

  final Map<String, List<Map<String, dynamic>>> _collections =
      <String, List<Map<String, dynamic>>>{};
  final Map<String, Map<String, DateTime>> _versions =
      <String, Map<String, DateTime>>{};
  Map<String, dynamic> _settings = AppSettings().toJson();
  List<SyncOperation> _outbox = <SyncOperation>[];

  static const List<String> syncedCollections = <String>[
    DbKeys.accounts,
    DbKeys.categories,
    DbKeys.budgets,
    DbKeys.goals,
    DbKeys.transactions,
    DbKeys.agenda,
    DbKeys.reminders,
  ];

  String? get userId => _userId;
  bool get loading => _loading;
  bool get migratingLocal => _migratingLocal;
  SyncState get syncState => _syncState;
  bool get isBound => _userId != null;

  bool get hasLocalData {
    for (final String key in <String>[...syncedCollections, DbKeys.settings]) {
      final Object? value = _local.raw[key];
      if (value is List && value.isNotEmpty) return true;
      if (value is Map && value.isNotEmpty) return true;
    }
    return false;
  }

  List<Map<String, dynamic>> items(String collection) =>
      List<Map<String, dynamic>>.from(
        _collections[collection] ?? const <Map<String, dynamic>>[],
      );

  Map<String, dynamic> settingsMap() => Map<String, dynamic>.from(_settings);

  Future<void> bindUser(String? userId) async {
    if (_userId == userId && _lastLoadedUserId == userId) return;
    final String? previous = _userId;
    _userId = userId;
    _loading = userId != null;
    _syncState = const SyncState();
    _outbox = <SyncOperation>[];
    _clearMemory();

    if (previous != null && previous != userId) {
      // Troca de conta: nunca deixar cache privado do usuário anterior na RAM.
      _clearMemory();
    }

    if (userId == null) {
      _lastLoadedUserId = null;
      _loading = false;
      _notify();
      return;
    }

    _loadLocalCache(userId);
    _notify();
    try {
      await _refreshFromRemote(userId);
      await _flushOutbox();
    } catch (e) {
      _syncState = _syncState.copyWith(lastError: _friendlyError(e));
    } finally {
      _loading = false;
      _lastLoadedUserId = userId;
      _notify();
    }
  }

  Future<void> signOut() async {
    final String? uid = _userId;
    _userId = null;
    _lastLoadedUserId = null;
    _outbox = <SyncOperation>[];
    _syncState = const SyncState();
    _clearMemory();
    if (uid != null) {
      _clearLocalCache(uid);
    }
    _notify();
  }

  /// Aplica migração local->Supabase após confirmação explícita do dono.
  /// [confirmServerPersisted] deve ser true somente depois que a leitura do
  /// servidor confirmar os registros.
  Future<void> migrateLocalToRemote({required String userId}) async {
    _ensureUser(userId);
    _migratingLocal = true;
    _notify();
    try {
      final List<SyncOperation> ops = <SyncOperation>[];
      for (final String collection in syncedCollections) {
        final List<Map<String, dynamic>> localItems = _local.listOf(collection);
        if (localItems.isEmpty) continue;
        ops.add(
          SyncOperation(
            id: _opId(),
            type: SyncOperationType.upsert,
            collection: collection,
            payload: <String, dynamic>{'items': localItems},
            createdAt: DateTime.now().toUtc(),
          ),
        );
      }
      final Map<String, dynamic> localSettings = _local.mapOf(DbKeys.settings);
      if (localSettings.isNotEmpty) {
        ops.add(
          SyncOperation(
            id: _opId(),
            type: SyncOperationType.saveSettings,
            collection: DbKeys.settings,
            payload: localSettings,
            createdAt: DateTime.now().toUtc(),
          ),
        );
      }
      for (final SyncOperation op in ops) {
        await _execute(op, userId: userId);
      }
      await _refreshFromRemote(userId);
      // Só marca migração concluída após leitura confirmada do servidor.
      _markMigrationDone(userId);
      _clearLegacyLocalData();
      await _local.flush();
    } finally {
      _migratingLocal = false;
      _notify();
    }
  }

  bool isMigrationDone(String userId) {
    final Map<String, dynamic> meta = _local.mapOf(_metaKey(userId));
    return meta['migratedLocal'] == true;
  }

  Future<void> upsertAll(
    String collection,
    List<Map<String, dynamic>> items, {
    List<String> deletedIds = const <String>[],
  }) async {
    final String uid = _requireUser();
    final List<Map<String, dynamic>> safeItems = items
        .map((Map<String, dynamic> e) => Map<String, dynamic>.from(e))
        .toList();
    final Map<String, DateTime> previousVersions =
        Map<String, DateTime>.from(_versions[collection] ?? const <String, DateTime>{});

    _collections[collection] = safeItems;
    _saveLocalCache(uid);
    _notify();

    final Map<String, String> baseVersions = <String, String>{};
    for (final Map<String, dynamic> item in safeItems) {
      final String id = item['id'] as String;
      final DateTime? v = previousVersions[id];
      if (v != null) baseVersions[id] = v.toIso8601String();
    }
    try {
      final Map<String, DateTime> confirmed = await _remote.upsert(
        uid,
        collection,
        safeItems,
        baseVersions: _parseVersions(baseVersions),
      );
      _versions.putIfAbsent(collection, () => <String, DateTime>{}).addAll(confirmed);
      for (final String deleted in deletedIds) {
        _versions[collection]?.remove(deleted);
      }
      _saveLocalCache(uid);
      _syncState = _syncState.copyWith(lastError: null, lastSyncedAt: DateTime.now().toUtc());
      _notify();
    } catch (e) {
      if (e is RemoteConflictException) {
        await _refreshFromRemote(uid);
        _syncState = _syncState.copyWith(lastError: _friendlyError(e));
        _notify();
        throw StateError(_friendlyError(e));
      }
      // Falha de conexão: mantém cache local, enfileira e NÃO confirma como salvo.
      final SyncOperation op = SyncOperation(
        id: _opId(),
        type: SyncOperationType.upsert,
        collection: collection,
        payload: <String, dynamic>{
          'items': safeItems,
          'deletedIds': deletedIds,
        },
        createdAt: DateTime.now().toUtc(),
        baseVersions: baseVersions,
      );
      _outbox.add(op);
      _saveLocalCache(uid);
      _syncState = _syncState.copyWith(
        pendingCount: _outbox.length,
        lastError: _friendlyError(e),
      );
      _notify();
      throw StateError(_friendlyError(e));
    }
  }

  Future<void> deleteIds(String collection, List<String> ids) async {
    if (ids.isEmpty) return;
    final String uid = _requireUser();
    final List<Map<String, dynamic>> current = items(collection);
    final Set<String> remove = ids.toSet();
    final List<Map<String, dynamic>> next =
        current.where((Map<String, dynamic> e) => !remove.contains(e['id'])).toList();
    final Map<String, String> baseVersions = <String, String>{};
    for (final String id in ids) {
      final DateTime? v = _versions[collection]?[id];
      if (v != null) baseVersions[id] = v.toIso8601String();
    }
    _collections[collection] = next;
    _saveLocalCache(uid);
    _notify();

    try {
      await _remote.delete(uid, collection, ids, baseVersions: _parseVersions(baseVersions));
      for (final String id in ids) {
        _versions[collection]?.remove(id);
      }
      _saveLocalCache(uid);
      _syncState = _syncState.copyWith(lastError: null, lastSyncedAt: DateTime.now().toUtc());
      _notify();
    } catch (e) {
      if (e is RemoteConflictException) {
        await _refreshFromRemote(uid);
        _syncState = _syncState.copyWith(lastError: _friendlyError(e));
        _notify();
        throw StateError(_friendlyError(e));
      }
      _outbox.add(
        SyncOperation(
          id: _opId(),
          type: SyncOperationType.delete,
          collection: collection,
          payload: <String, dynamic>{'ids': ids},
          createdAt: DateTime.now().toUtc(),
          baseVersions: baseVersions,
        ),
      );
      _saveLocalCache(uid);
      _syncState = _syncState.copyWith(
        pendingCount: _outbox.length,
        lastError: _friendlyError(e),
      );
      _notify();
      throw StateError(_friendlyError(e));
    }
  }

  Future<void> saveSettings(Map<String, dynamic> settings) async {
    final String uid = _requireUser();
    _settings = Map<String, dynamic>.from(settings);
    _saveLocalCache(uid);
    _notify();
    try {
      await _remote.saveSettings(uid, _settings);
      _syncState = _syncState.copyWith(lastError: null, lastSyncedAt: DateTime.now().toUtc());
      _saveLocalCache(uid);
      _notify();
    } catch (e) {
      _outbox.add(
        SyncOperation(
          id: _opId(),
          type: SyncOperationType.saveSettings,
          collection: DbKeys.settings,
          payload: Map<String, dynamic>.from(settings),
          createdAt: DateTime.now().toUtc(),
        ),
      );
      _saveLocalCache(uid);
      _syncState = _syncState.copyWith(
        pendingCount: _outbox.length,
        lastError: _friendlyError(e),
      );
      _notify();
      throw StateError(_friendlyError(e));
    }
  }

  Future<void> flushPending() => _flushOutbox();

  Future<void> _flushOutbox() {
    final String? uid = _userId;
    if (uid == null || _outbox.isEmpty) return Future<void>.value();
    _syncQueue = _syncQueue.then((_) async {
      _syncState = _syncState.copyWith(syncing: true, pendingCount: _outbox.length);
      _notify();
      while (_outbox.isNotEmpty && _userId == uid) {
        final SyncOperation op = _outbox.first;
        try {
          await _execute(op, userId: uid);
          _outbox.removeAt(0);
          _saveLocalCache(uid);
          _syncState = _syncState.copyWith(
            pendingCount: _outbox.length,
            lastError: null,
            lastSyncedAt: DateTime.now().toUtc(),
          );
          _notify();
        } catch (e) {
          _syncState = _syncState.copyWith(
            syncing: false,
            pendingCount: _outbox.length,
            lastError: _friendlyError(e),
          );
          _notify();
          return;
        }
      }
      _syncState = _syncState.copyWith(syncing: false, pendingCount: _outbox.length);
      _notify();
    });
    return _syncQueue;
  }

  Future<void> _execute(SyncOperation op, {required String userId}) async {
    switch (op.type) {
      case SyncOperationType.upsert:
        final List<Map<String, dynamic>> items =
            ((op.payload['items'] as List?) ?? const <Object>[])
                .whereType<Map<dynamic, dynamic>>()
                .map((Map<dynamic, dynamic> e) => e.cast<String, dynamic>())
                .toList();
        final Map<String, DateTime> confirmed = await _remote.upsert(
          userId,
          op.collection,
          items,
          baseVersions: _parseVersions(op.baseVersions),
        );
        _versions
            .putIfAbsent(op.collection, () => <String, DateTime>{})
            .addAll(confirmed);
        final List<dynamic> deleted = (op.payload['deletedIds'] as List?) ?? const <dynamic>[];
        for (final dynamic id in deleted) {
          _versions[op.collection]?.remove('$id');
        }
        break;
      case SyncOperationType.delete:
        final List<String> ids = ((op.payload['ids'] as List?) ?? const <Object>[])
            .map((Object? e) => '$e')
            .toList();
        await _remote.delete(
          userId,
          op.collection,
          ids,
          baseVersions: _parseVersions(op.baseVersions),
        );
        for (final String id in ids) {
          _versions[op.collection]?.remove(id);
        }
        break;
      case SyncOperationType.saveSettings:
        await _remote.saveSettings(userId, op.payload);
        break;
    }
  }

  Future<void> _refreshFromRemote(String userId) async {
    final UserDataSnapshot snapshot = await _remote.fetchAll(userId);
    if (_userId != userId) return;
    for (final String collection in syncedCollections) {
      _collections[collection] = List<Map<String, dynamic>>.from(
        snapshot.collections[collection] ?? const <Map<String, dynamic>>[],
      );
      _versions[collection] = Map<String, DateTime>.from(
        snapshot.versions[collection] ?? const <String, DateTime>{},
      );
    }
    if (snapshot.settings != null) {
      _settings = snapshot.settings!;
    } else {
      // Primeira sessão remota: salva defaults localmente e tenta subir.
      _settings = AppSettings().toJson();
      try {
        await _remote.saveSettings(userId, _settings);
      } catch (_) {
        // Mantém defaults locais; o usuário ainda pode configurar depois.
      }
    }
    _saveLocalCache(userId);
    _syncState = _syncState.copyWith(lastError: null, lastSyncedAt: DateTime.now().toUtc());
  }

  void _loadLocalCache(String userId) {
    final Map<String, dynamic> cache = _local.mapOf(_cacheKey(userId));
    if (cache.isEmpty) {
      _clearMemory();
      _loadOutbox(userId);
      return;
    }
    for (final String collection in syncedCollections) {
      final Object? value = cache[collection];
      if (value is List) {
        _collections[collection] = value
            .whereType<Map<dynamic, dynamic>>()
            .map((Map<dynamic, dynamic> e) => e.cast<String, dynamic>())
            .toList();
      }
    }
    final Object? settings = cache[DbKeys.settings];
    if (settings is Map) {
      _settings = settings.cast<String, dynamic>();
    }
    final Object? versions = cache['versions'];
    if (versions is Map) {
      for (final MapEntry<dynamic, dynamic> entry in versions.entries) {
        final Object? inner = entry.value;
        if (inner is! Map) continue;
        _versions['${entry.key}'] = inner.map(
          (dynamic k, dynamic v) => MapEntry('$k', DateTime.parse('$v').toUtc()),
        );
      }
    }
    _loadOutbox(userId);
  }

  void _loadOutbox(String userId) {
    final List<Map<String, dynamic>> ops = _local.listOf(_outboxKey(userId));
    _outbox = ops.map(SyncOperation.fromJson).toList();
    _syncState = _syncState.copyWith(pendingCount: _outbox.length);
  }

  void _saveLocalCache(String userId) {
    final Map<String, dynamic> cache = <String, dynamic>{
      'owner': userId,
      'cachedAt': DateTime.now().toUtc().toIso8601String(),
      for (final String collection in syncedCollections)
        collection: _collections[collection] ?? <Map<String, dynamic>>[],
      DbKeys.settings: _settings,
      'versions': _versions.map(
        (String collection, Map<String, DateTime> value) => MapEntry(
          collection,
          value.map((String id, DateTime dt) => MapEntry(id, dt.toIso8601String())),
        ),
      ),
    };
    _local.setMap(_cacheKey(userId), cache);
    _local.setList(
      _outboxKey(userId),
      _outbox.map((SyncOperation e) => e.toJson()).toList(),
    );
  }

  void _clearLocalCache(String userId) {
    _local.setMap(_cacheKey(userId), <String, dynamic>{});
    _local.setList(_outboxKey(userId), const <Map<String, dynamic>>[]);
  }

  void _clearLegacyLocalData() {
    for (final String key in <String>[
      DbKeys.transactions,
      DbKeys.categories,
      DbKeys.accounts,
      DbKeys.agenda,
      DbKeys.reminders,
      DbKeys.budgets,
      DbKeys.goals,
      DbKeys.settings,
    ]) {
      final Object? value = _local.raw[key];
      if (value is List) _local.setList(key, const <Map<String, dynamic>>[]);
      if (value is Map) _local.setMap(key, const <String, dynamic>{});
    }
  }

  void _markMigrationDone(String userId) {
    _local.setMap(_metaKey(userId), <String, dynamic>{
      'migratedLocal': true,
      'migratedAt': DateTime.now().toUtc().toIso8601String(),
    });
  }

  void _clearMemory() {
    _collections.clear();
    _versions.clear();
    _settings = AppSettings().toJson();
  }

  void _ensureUser(String userId) {
    if (_userId != userId) {
      throw StateError('Usuário autenticado não corresponde ao store ativo.');
    }
  }

  String _requireUser() {
    final String? uid = _userId;
    if (uid == null) {
      throw StateError('Nenhum usuário autenticado para salvar dados.');
    }
    return uid;
  }

  static String _cacheKey(String userId) => 'zoom_cache_$userId';
  static String _outboxKey(String userId) => 'zoom_outbox_$userId';
  static String _metaKey(String userId) => 'zoom_meta_$userId';

  static String _opId() =>
      '${DateTime.now().microsecondsSinceEpoch}-${DateTime.now().millisecondsSinceEpoch % 997}';

  static Map<String, DateTime> _parseVersions(Map<String, String> raw) {
    final Map<String, DateTime> out = <String, DateTime>{};
    raw.forEach((String key, String value) {
      final DateTime? parsed = DateTime.tryParse(value);
      if (parsed != null) out[key] = parsed.toUtc();
    });
    return out;
  }

  static String _friendlyError(Object error) {
    if (error is RemoteConflictException) {
      return 'Este dado foi alterado em outro dispositivo. Atualizei com a versão mais recente; revise e tente novamente.';
    }
    final String text = error.toString();
    if (text.contains('SocketException') ||
        text.contains('Failed host lookup') ||
        text.contains('XMLHttpRequest error') ||
        text.contains('Network') ||
        text.contains('ClientException')) {
      return 'Sem conexão com o servidor. A alteração ficou pendente e não foi confirmada como salva.';
    }
    return text.replaceFirst('StateError: ', '');
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
