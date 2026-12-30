import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../core/constants.dart';
import '../models/app_settings.dart';
import '../remote/user_data_repository.dart';

/// Store em mem?ria sincronizado com Supabase (fonte oficial).
///
/// N?o usa banco local do navegador/dispositivo. O estado em mem?ria existe
/// apenas para a sess?o autenticada atual.
class UserDataStore extends ChangeNotifier {
  UserDataStore({required UserDataRepository remote}) : _remote = remote;

  final UserDataRepository _remote;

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

  /// Sem banco local: n?o h? migra??o local pendente.
  bool get hasLocalData => false;

  bool isMigrationDone(String userId) => true;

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
    _lastError = null;
    _clearMemory();

    if (previous != null && previous != userId) {
      _clearMemory();
    }

    if (userId == null) {
      _lastLoadedUserId = null;
      _loading = false;
      _notify();
      return;
    }

    _notify();
    try {
      await _refreshFromRemote(userId);
    } catch (e) {
      _lastError = _friendlyError(e);
    } finally {
      _loading = false;
      _lastLoadedUserId = userId;
      _notify();
    }
  }

  Future<void> signOut() async {
    _userId = null;
    _lastLoadedUserId = null;
    _lastError = null;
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
    final List<Map<String, dynamic>> safeItems = items
        .map((Map<String, dynamic> e) => Map<String, dynamic>.from(e))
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

    try {
      final Map<String, DateTime> confirmed = await _remote.upsert(
        uid,
        collection,
        safeItems,
        baseVersions: baseVersions,
      );
      _collections[collection] = safeItems;
      final Map<String, DateTime> versions =
          _versions.putIfAbsent(collection, () => <String, DateTime>{});
      versions.addAll(confirmed);
      for (final String deleted in deletedIds) {
        _versions[collection]?.remove(deleted);
      }
      _lastError = null;
      _notify();
    } catch (e) {
      if (e is RemoteConflictException) {
        await _refreshFromRemote(uid);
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
    final List<String> deletedIds =
        (_collections[collection] ?? const <Map<String, dynamic>>[])
            .map((Map<String, dynamic> e) => e['id'] as String? ?? '')
            .where((String id) => id.isNotEmpty && !nextIds.contains(id))
            .toList();
    await upsertAll(collection, safeItems, deletedIds: deletedIds);
    if (deletedIds.isNotEmpty) {
      await deleteIds(collection, deletedIds);
    }
  }

  Future<void> deleteIds(String collection, List<String> ids) async {
    if (ids.isEmpty) return;
    final String uid = _requireUser();
    final Map<String, DateTime> baseVersions = <String, DateTime>{};
    for (final String id in ids) {
      final DateTime? v = _versions[collection]?[id];
      if (v != null) baseVersions[id] = v;
    }

    try {
      await _remote.delete(
        uid,
        collection,
        ids,
        baseVersions: baseVersions,
      );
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
      if (e is RemoteConflictException) {
        await _refreshFromRemote(uid);
      }
      _lastError = _friendlyError(e);
      _notify();
      throw StateError(_friendlyError(e));
    }
  }

  Future<void> saveSettings(Map<String, dynamic> settings) async {
    final String uid = _requireUser();
    try {
      await _remote.saveSettings(uid, settings);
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
      _settings = AppSettings().toJson();
      try {
        await _remote.saveSettings(userId, _settings);
      } catch (_) {
        // Mant?m defaults em mem?ria; pr?ximo save tentar? novamente.
      }
    }
    _lastError = null;
  }

  void _clearMemory() {
    _collections.clear();
    _versions.clear();
    _settings = AppSettings().toJson();
  }

  void _ensureUser(String userId) {
    if (_userId != userId) {
      throw StateError('Usu?rio autenticado n?o corresponde ao store ativo.');
    }
  }

  String _requireUser() {
    final String? uid = _userId;
    if (uid == null) {
      throw StateError('Nenhum usu?rio autenticado para salvar dados.');
    }
    return uid;
  }

  static String _friendlyError(Object error) {
    if (error is RemoteConflictException) {
      return 'Este dado foi alterado em outro dispositivo. Atualizei com a vers?o mais recente; revise e tente novamente.';
    }
    final String text = error.toString();
    if (text.contains('SocketException') ||
        text.contains('Failed host lookup') ||
        text.contains('XMLHttpRequest error') ||
        text.contains('Network') ||
        text.contains('ClientException')) {
      return 'Sem conex?o com o servidor. A altera??o n?o foi salva.';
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
