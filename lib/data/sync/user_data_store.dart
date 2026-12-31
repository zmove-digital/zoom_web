import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../core/constants.dart';
import '../models/app_settings.dart';
import '../remote/user_data_repository.dart';

/// Store em memória sincronizado com Supabase (fonte oficial).
///
/// Não usa banco local do navegador/dispositivo. O estado em memória existe
/// apenas para a sessão autenticada atual.
class UserDataStore extends ChangeNotifier {
  UserDataStore({
    required UserDataRepository remote,
    String? Function()? currentUserId,
  })  : _remote = remote,
        _currentUserId = currentUserId;

  final UserDataRepository _remote;
  final String? Function()? _currentUserId;

  String? _userId;
  String? _lastLoadedUserId;
  bool _loading = false;
  bool _migratingLocal = false;
  bool _disposed = false;
  String? _lastError;

  final Map<String, List<Map<String, dynamic>>> _collections =
      <String, List<Map<String, dynamic>>>{};
  final Map<String, Map<String, DateTime>> _versions =
      <String, Map<String, DateTime>>{};
  Map<String, dynamic> _settings = AppSettings().toJson();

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
  String? get lastError => _lastError;
  bool get isBound => _userId != null;
  bool get hasLoadedSnapshot =>
      _lastLoadedUserId != null && _lastLoadedUserId == _userId;

  /// Sem banco local: não há migração local pendente.
  bool get hasLocalData => false;

  bool isMigrationDone(String userId) => true;

  List<Map<String, dynamic>> items(String collection) =>
      List<Map<String, dynamic>>.from(
        _collections[collection] ?? const <Map<String, dynamic>>[],
      );

  Map<String, dynamic> settingsMap() => Map<String, dynamic>.from(_settings);

  int _bindToken = 0;

  Future<void> bindUser(String? userId) async {
    final String? current = _currentUserId?.call();
    if (current != null && current != userId) {
      await signOut();
      return;
    }
    if (_userId == userId &&
        _lastLoadedUserId == userId &&
        !_loading &&
        _lastError == null) {
      return;
    }
    final int token = ++_bindToken;
    _userId = userId;
    _lastError = null;
    _lastLoadedUserId = null;
    _clearMemory();

    if (userId == null) {
      _loading = false;
      _notify();
      return;
    }

    _loading = true;
    _notify();
    try {
      await _refreshFromRemote(userId, token: token);
      if (!_isCurrentBind(token, userId)) return;
      _lastLoadedUserId = userId;
      _lastError = null;
    } catch (e) {
      if (!_isCurrentBind(token, userId)) return;
      _clearMemory();
      _lastError = _friendlyError(e);
      _lastLoadedUserId = null;
    } finally {
      if (_isCurrentBind(token, userId)) {
        _loading = false;
        _notify();
      }
    }
  }

  Future<void> signOut() async {
    _bindToken++;
    _userId = null;
    _lastLoadedUserId = null;
    _lastError = null;
    _loading = false;
    _clearMemory();
    _notify();
  }

  Future<void> migrateLocalToRemote({required String userId}) async {
    _ensureUser(userId);
    _migratingLocal = false;
    _notify();
  }

  Future<void> upsertAll(
    String collection,
    List<Map<String, dynamic>> items, {
    List<String> deletedIds = const <String>[],
  }) async {
    final String uid = _requireUser();
    final int opToken = _bindToken;
    final List<Map<String, dynamic>> safeItems = items
        .map((Map<String, dynamic> e) => Map<String, dynamic>.from(e))
        .toList();
    final List<String> safeDeletedIds = deletedIds
        .where((String id) => id.isNotEmpty)
        .toSet()
        .toList();
    final Map<String, DateTime> previousVersions = Map<String, DateTime>.from(
      _versions[collection] ?? const <String, DateTime>{},
    );

    final Map<String, DateTime> baseVersions = <String, DateTime>{};
    for (final Map<String, dynamic> item in safeItems) {
      final String? id = item['id'] as String?;
      if (id == null) continue;
      final DateTime? v = previousVersions[id];
      if (v != null) baseVersions[id] = v;
    }
    final Map<String, DateTime> deleteBaseVersions = <String, DateTime>{};
    for (final String id in safeDeletedIds) {
      final DateTime? v = previousVersions[id];
      if (v != null) deleteBaseVersions[id] = v;
    }

    try {
      _ensureOperationCurrent(opToken, uid);
      if (safeDeletedIds.isNotEmpty) {
        await _remote.delete(
          uid,
          collection,
          safeDeletedIds,
          baseVersions: deleteBaseVersions,
        );
        _ensureOperationCurrent(opToken, uid);
      }
      Map<String, DateTime> confirmed = const <String, DateTime>{};
      if (safeItems.isNotEmpty) {
        confirmed = await _remote.upsert(
          uid,
          collection,
          safeItems,
          baseVersions: baseVersions,
        );
        _ensureOperationCurrent(opToken, uid);
      }
      _collections[collection] = safeItems;
      final Map<String, DateTime> versions =
          _versions.putIfAbsent(collection, () => <String, DateTime>{});
      for (final String deleted in safeDeletedIds) {
        versions.remove(deleted);
      }
      versions.addAll(confirmed);
      _lastError = null;
      _notify();
    } catch (e) {
      if (opToken != _bindToken || _userId != uid) rethrow;
      if (e is RemoteConflictException && _userId == uid) {
        try {
          await _refreshFromRemote(uid, token: _bindToken);
        } catch (_) {
          // Mantém estado atual; erro original será reportado.
        }
      }
      _lastError = _friendlyError(e);
      _notify();
      throw StateError(_friendlyError(e));
    }
  }

  Future<void> replaceCollection(
    String collection,
    List<Map<String, dynamic>> items,
  ) async {
    _requireUser();
    final List<Map<String, dynamic>> safeItems = items
        .map((Map<String, dynamic> e) => Map<String, dynamic>.from(e))
        .toList();
    final Set<String> nextIds = safeItems
        .map((Map<String, dynamic> e) => e['id'] as String? ?? '')
        .where((String id) => id.isNotEmpty)
        .toSet();
    final Set<String> knownIds = <String>{
      ...?_versions[collection]?.keys,
      ...(_collections[collection] ?? const <Map<String, dynamic>>[])
          .map((Map<String, dynamic> e) => e['id'] as String? ?? ''),
    };
    final List<String> deletedIds =
        knownIds.where((String id) => id.isNotEmpty && !nextIds.contains(id)).toList();
    await upsertAll(collection, safeItems, deletedIds: deletedIds);
  }

  Future<void> deleteIds(String collection, List<String> ids) async {
    if (ids.isEmpty) return;
    final String uid = _requireUser();
    final int opToken = _bindToken;
    final Map<String, DateTime> baseVersions = <String, DateTime>{};
    for (final String id in ids) {
      final DateTime? v = _versions[collection]?[id];
      if (v != null) baseVersions[id] = v;
    }

    try {
      _ensureOperationCurrent(opToken, uid);
      await _remote.delete(
        uid,
        collection,
        ids,
        baseVersions: baseVersions,
      );
      _ensureOperationCurrent(opToken, uid);
      final List<Map<String, dynamic>> current = items(collection);
      final Set<String> remove = ids.toSet();
      _collections[collection] = current
          .where((Map<String, dynamic> e) => !remove.contains(e['id']))
          .toList();
      for (final String id in ids) {
        _versions[collection]?.remove(id);
      }
      _lastError = null;
      _notify();
    } catch (e) {
      if (opToken != _bindToken || _userId != uid) rethrow;
      if (e is RemoteConflictException && _userId == uid) {
        try {
          await _refreshFromRemote(uid, token: _bindToken);
        } catch (_) {
          // Mantém estado atual; erro original será reportado.
        }
      }
      _lastError = _friendlyError(e);
      _notify();
      throw StateError(_friendlyError(e));
    }
  }

  Future<void> saveSettings(Map<String, dynamic> settings) async {
    final String uid = _requireUser();
    final int opToken = _bindToken;
    try {
      _ensureOperationCurrent(opToken, uid);
      await _remote.saveSettings(uid, settings);
      _ensureOperationCurrent(opToken, uid);
      _settings = Map<String, dynamic>.from(settings);
      _lastError = null;
      _notify();
    } catch (e) {
      _lastError = _friendlyError(e);
      _notify();
      throw StateError(_friendlyError(e));
    }
  }

  Future<void> flushPending() async {}

  Future<void> _refreshFromRemote(String userId, {int? token}) async {
    final UserDataSnapshot snapshot = await _remote.fetchAll(userId);
    if (!_isCurrentBind(token, userId)) return;

    final Map<String, List<Map<String, dynamic>>> nextCollections =
        <String, List<Map<String, dynamic>>>{};
    final Map<String, Map<String, DateTime>> nextVersions =
        <String, Map<String, DateTime>>{};
    for (final String collection in syncedCollections) {
      nextCollections[collection] = List<Map<String, dynamic>>.from(
        snapshot.collections[collection] ?? const <Map<String, dynamic>>[],
      );
      nextVersions[collection] = Map<String, DateTime>.from(
        snapshot.versions[collection] ?? const <String, DateTime>{},
      );
    }

    final Map<String, dynamic> nextSettings = snapshot.settings == null
        ? AppSettings().toJson()
        : Map<String, dynamic>.from(snapshot.settings!);
    if (snapshot.settings == null) {
      await _remote.saveSettings(userId, nextSettings);
      if (!_isCurrentBind(token, userId)) return;
    }

    // Aplica o snapshot completo de uma vez: nunca há coleções parciais.
    _collections
      ..clear()
      ..addAll(nextCollections);
    _versions
      ..clear()
      ..addAll(nextVersions);
    _settings = nextSettings;
    _lastError = null;
  }

  void _ensureOperationCurrent(int token, String uid) {
    if (token != _bindToken || _userId != uid) {
      throw StateError('Sessão alterada. Operação cancelada para proteger a conta atual.');
    }
    final String? current = _currentUserId?.call();
    if (current != null && current != uid) {
      throw StateError('Sessão alterada. Operação cancelada para proteger a conta atual.');
    }
  }

  bool _isCurrentBind(int? token, String userId) {
    if (_userId != userId) return false;
    if (token != null && token != _bindToken) return false;
    final String? current = _currentUserId?.call();
    if (current != null && current != userId) return false;
    return true;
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
    final String? current = _currentUserId?.call();
    if (current != null && current != uid) {
      throw StateError('Sessão alterada. Recarregue seus dados antes de salvar.');
    }
    return uid;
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
      return 'Sem conexão com o servidor. A alteração não foi salva.';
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
