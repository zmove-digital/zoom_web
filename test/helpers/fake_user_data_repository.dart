import 'dart:io';

import 'package:zoom/core/constants.dart';
import 'package:zoom/data/remote/user_data_repository.dart';

/// Repositório em memória por usuário, usado para testar isolamento,
/// concorrência e persistência de exclusões sem depender do Supabase.
class FakeUserDataRepository implements UserDataRepository {
  FakeUserDataRepository({this.onOperation, this.failFetchFor});

  final Map<String, Map<String, List<Map<String, dynamic>>>> _data =
      <String, Map<String, List<Map<String, dynamic>>>>{};
  final Map<String, Map<String, dynamic>> _settings =
      <String, Map<String, dynamic>>{};
  final Map<String, Map<String, DateTime>> _versions =
      <String, Map<String, DateTime>>{};

  final Future<void> Function(String operation, String userId, String collection)?
      onOperation;
  String? failFetchFor;
  String? failUpsertFor;

  final List<String> operations = <String>[];
  DateTime _clock = DateTime.utc(2026, 12, 29);

  static const List<String> collections = <String>[
    DbKeys.accounts,
    DbKeys.categories,
    DbKeys.budgets,
    DbKeys.goals,
    DbKeys.transactions,
    DbKeys.agenda,
    DbKeys.reminders,
  ];

  void seed(String userId, String collection, List<Map<String, dynamic>> items) {
    final Map<String, List<Map<String, dynamic>>> userData =
        _data.putIfAbsent(userId, () => <String, List<Map<String, dynamic>>>{});
    userData[collection] = items
        .map((Map<String, dynamic> e) => Map<String, dynamic>.from(e))
        .toList();
    final Map<String, DateTime> versions =
        _versions.putIfAbsent('$userId:$collection', () => <String, DateTime>{});
    for (final Map<String, dynamic> item in items) {
      versions[item['id'] as String] = _nextTimestamp();
    }
  }

  List<Map<String, dynamic>> rows(String userId, String collection) =>
      List<Map<String, dynamic>>.from(
        _data[userId]?[collection] ?? const <Map<String, dynamic>>[],
      );

  Map<String, dynamic>? settingsOf(String userId) => _settings[userId];

  DateTime _nextTimestamp() {
    _clock = _clock.add(const Duration(milliseconds: 1));
    return _clock;
  }

  /// Simula alteração concorrente de outro dispositivo neste registro.
  void bumpRemote(String userId, String collection, String id) {
    final Map<String, DateTime> versions =
        _versions.putIfAbsent('$userId:$collection', () => <String, DateTime>{});
    if (versions.containsKey(id)) {
      versions[id] = _clock.add(const Duration(seconds: 10));
      _clock = versions[id]!;
    }
  }

  Future<void> _record(String operation, String userId, String collection) async {
    operations.add('$operation:$userId:$collection');
    await onOperation?.call(operation, userId, collection);
  }

  @override
  Future<UserDataSnapshot> fetchAll(String userId) async {
    await _record('fetchAll', userId, 'all');
    if (failFetchFor != null && failFetchFor == userId) {
      throw SocketException('Falha de conexão ao carregar $userId');
    }
    final Map<String, List<Map<String, dynamic>>> collections =
        <String, List<Map<String, dynamic>>>{};
    final Map<String, Map<String, DateTime>> versions =
        <String, Map<String, DateTime>>{};
    for (final String collection in FakeUserDataRepository.collections) {
      collections[collection] = rows(userId, collection);
      versions[collection] = Map<String, DateTime>.from(
        _versions['$userId:$collection'] ?? const <String, DateTime>{},
      );
    }
    return UserDataSnapshot(
      collections: collections,
      settings: _settings[userId],
      versions: versions,
    );
  }

  @override
  Future<Map<String, DateTime>> upsert(
    String userId,
    String collection,
    List<Map<String, dynamic>> items, {
    Map<String, DateTime>? baseVersions,
  }) async {
    await _record('upsert', userId, collection);
    if (failUpsertFor != null && failUpsertFor == userId) {
      throw SocketException('Falha de rede ao gravar $userId');
    }
    final Map<String, List<Map<String, dynamic>>> userData =
        _data.putIfAbsent(userId, () => <String, List<Map<String, dynamic>>>{});
    final Map<String, DateTime> versions =
        _versions.putIfAbsent('$userId:$collection', () => <String, DateTime>{});
    final Map<String, Map<String, dynamic>> byId = <String, Map<String, dynamic>>{
      for (final Map<String, dynamic> row in userData[collection] ?? <Map<String, dynamic>>[])
        row['id'] as String: row,
    };
    final Map<String, DateTime> confirmed = <String, DateTime>{};
    for (final Map<String, dynamic> item in items) {
      final String id = item['id'] as String;
      final DateTime? base = baseVersions?[id];
      final DateTime? remote = versions[id];
      if (remote != null && base != null && remote.difference(base).inSeconds > 2) {
        throw RemoteConflictException(
          collection: collection,
          ids: <String>[id],
          remoteVersions: <String, DateTime>{id: remote},
        );
      }
      final DateTime next = _nextTimestamp();
      byId[id] = Map<String, dynamic>.from(item);
      versions[id] = next;
      confirmed[id] = next;
    }
    userData[collection] = byId.values.toList();
    return confirmed;
  }

  @override
  Future<void> delete(
    String userId,
    String collection,
    List<String> ids, {
    Map<String, DateTime>? baseVersions,
  }) async {
    await _record('delete', userId, collection);
    final Map<String, List<Map<String, dynamic>>> userData =
        _data.putIfAbsent(userId, () => <String, List<Map<String, dynamic>>>{});
    final Map<String, DateTime> versions =
        _versions.putIfAbsent('$userId:$collection', () => <String, DateTime>{});
    for (final String id in ids) {
      final DateTime? base = baseVersions?[id];
      final DateTime? remote = versions[id];
      if (remote != null && base != null && remote.difference(base).inSeconds > 2) {
        throw RemoteConflictException(
          collection: collection,
          ids: <String>[id],
          remoteVersions: <String, DateTime>{id: remote},
        );
      }
      versions.remove(id);
    }
    final Set<String> remove = ids.toSet();
    userData[collection] = (userData[collection] ?? <Map<String, dynamic>>[])
        .where((Map<String, dynamic> row) => !remove.contains(row['id']))
        .toList();
  }

  @override
  Future<DateTime> saveSettings(
    String userId,
    Map<String, dynamic> settings, {
    String? pinHash,
    String? pinSalt,
  }) async {
    await _record('saveSettings', userId, 'settings');
    _settings[userId] = Map<String, dynamic>.from(settings);
    return _nextTimestamp();
  }
}
