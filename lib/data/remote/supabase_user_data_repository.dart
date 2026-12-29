import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/constants.dart';
import 'supabase_row_mapper.dart';
import 'user_data_repository.dart';

/// Implementação oficial do repositório sobre o Supabase Data API.
///
/// A autorização não depende deste código: RLS + trigger `zoom_enforce_owner`
/// garantem no PostgreSQL que nenhum cliente acesse ou modifique dados de
/// outro `auth.uid()`. Ainda assim, todas as consultas filtram por `user_id`.
class SupabaseUserDataRepository implements UserDataRepository {
  SupabaseUserDataRepository({
    SupabaseClient? client,
    SupabaseRowMapper? mapper,
  })  : _client = client ?? Supabase.instance.client,
        _mapper = mapper ?? const SupabaseRowMapper();

  final SupabaseClient _client;
  final SupabaseRowMapper _mapper;

  static const Duration _clockTolerance = Duration(seconds: 2);

  @override
  Future<UserDataSnapshot> fetchAll(String userId) async {
    final Map<String, List<Map<String, dynamic>>> raw =
        <String, List<Map<String, dynamic>>>{};
    final Map<String, Map<String, DateTime>> versions =
        <String, Map<String, DateTime>>{};

    for (final MapEntry<String, String> entry
        in SupabaseRowMapper.collections.entries) {
      final List<Map<String, dynamic>> rows = await _client
          .from(entry.value)
          .select()
          .eq('user_id', userId);
      raw[entry.value] = rows;
      versions[entry.key] = _versionsOf(rows);
    }
    raw[SupabaseRowMapper.goalContributionsTable] = await _client
        .from(SupabaseRowMapper.goalContributionsTable)
        .select()
        .eq('user_id', userId);

    final Map<String, List<Map<String, dynamic>>> collections =
        <String, List<Map<String, dynamic>>>{};
    for (final String key in SupabaseRowMapper.collections.keys) {
      collections[key] = _mapper.fromRemoteRows(key, raw);
    }

    final List<Map<String, dynamic>> settingsRows = await _client
        .from(SupabaseRowMapper.settingsTable)
        .select()
        .eq('user_id', userId)
        .limit(1);
    final Map<String, dynamic>? settings = settingsRows.isEmpty
        ? null
        : _mapper.fromRemoteSettings(settingsRows.first);

    return UserDataSnapshot(
      collections: collections,
      settings: settings,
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
    if (items.isEmpty) return const <String, DateTime>{};
    final Map<String, List<Map<String, dynamic>>> byTable =
        _mapper.toRemoteRows(collection, userId, items);
    final String mainTable = SupabaseRowMapper.collections[collection]!;

    final List<String> ids = items
        .map((Map<String, dynamic> e) => e['id'] as String)
        .toList(growable: false);
    final Map<String, DateTime> remoteVersions =
        await _remoteVersions(mainTable, userId, ids);
    _assertNoConflict(collection, baseVersions, remoteVersions);

    // Metas: remove contribuições excluídas localmente antes de reinserir.
    if (collection == DbKeys.goals) {
      final List<Map<String, dynamic>> contributions =
          byTable[SupabaseRowMapper.goalContributionsTable] ??
              const <Map<String, dynamic>>[];
      final Set<String> wantedIds = contributions
          .map((Map<String, dynamic> e) => e['id'] as String)
          .toSet();
      final List<Map<String, dynamic>> existing = await _client
          .from(SupabaseRowMapper.goalContributionsTable)
          .select('id')
          .eq('user_id', userId)
          .inFilter('goal_id', ids);
      final List<String> obsolete = existing
          .map((Map<String, dynamic> e) => e['id'] as String)
          .where((String id) => !wantedIds.contains(id))
          .toList();
      if (obsolete.isNotEmpty) {
        await _client
            .from(SupabaseRowMapper.goalContributionsTable)
            .delete()
            .eq('user_id', userId)
            .inFilter('id', obsolete);
      }
    }

    final Map<String, DateTime> confirmed = <String, DateTime>{};
    final List<Map<String, dynamic>> mainRows = await _client
        .from(mainTable)
        .upsert(byTable[mainTable]!, onConflict: 'user_id,id')
        .select('id,updated_at');
    confirmed.addAll(_versionsOf(mainRows));

    final List<Map<String, dynamic>> contributionRows =
        byTable[SupabaseRowMapper.goalContributionsTable] ??
            const <Map<String, dynamic>>[];
    if (contributionRows.isNotEmpty) {
      await _client
          .from(SupabaseRowMapper.goalContributionsTable)
          .upsert(contributionRows, onConflict: 'user_id,id')
          .select('id,updated_at');
    }
    return confirmed;
  }

  @override
  Future<void> delete(
    String userId,
    String collection,
    List<String> ids, {
    Map<String, DateTime>? baseVersions,
  }) async {
    if (ids.isEmpty) return;
    final String table = SupabaseRowMapper.collections[collection]!;
    final Map<String, DateTime> remoteVersions =
        await _remoteVersions(table, userId, ids);
    _assertNoConflict(collection, baseVersions, remoteVersions);
    await _client
        .from(table)
        .delete()
        .eq('user_id', userId)
        .inFilter('id', ids);
  }

  @override
  Future<DateTime> saveSettings(
    String userId,
    Map<String, dynamic> settings, {
    String? pinHash,
    String? pinSalt,
  }) async {
    final Map<String, dynamic> row = _mapper.toRemoteSettings(
      userId,
      settings,
      pinHash: pinHash,
      pinSalt: pinSalt,
    );
    final List<Map<String, dynamic>> saved = await _client
        .from(SupabaseRowMapper.settingsTable)
        .upsert(row, onConflict: 'user_id')
        .select('updated_at');
    if (saved.isEmpty) {
      throw StateError('Configurações não confirmadas pelo servidor');
    }
    return _parseTimestamp(saved.first['updated_at']);
  }

  Future<Map<String, DateTime>> _remoteVersions(
    String table,
    String userId,
    List<String> ids,
  ) async {
    final List<Map<String, dynamic>> rows = await _client
        .from(table)
        .select('id,updated_at')
        .eq('user_id', userId)
        .inFilter('id', ids);
    return _versionsOf(rows);
  }

  void _assertNoConflict(
    String collection,
    Map<String, DateTime>? baseVersions,
    Map<String, DateTime> remoteVersions,
  ) {
    final List<String> conflicts = <String>[];
    remoteVersions.forEach((String id, DateTime remoteUpdated) {
      final DateTime? base = baseVersions?[id];
      if (base == null) {
        // Registro criado em outro dispositivo com o mesmo ID local.
        conflicts.add(id);
        return;
      }
      if (remoteUpdated.difference(base) > _clockTolerance) {
        conflicts.add(id);
      }
    });
    if (conflicts.isNotEmpty) {
      throw RemoteConflictException(
        collection: collection,
        ids: conflicts,
        remoteVersions: remoteVersions,
      );
    }
  }

  static Map<String, DateTime> _versionsOf(List<Map<String, dynamic>> rows) {
    final Map<String, DateTime> result = <String, DateTime>{};
    for (final Map<String, dynamic> row in rows) {
      final Object? id = row['id'];
      final Object? updated = row['updated_at'];
      if (id == null || updated == null) continue;
      result[id.toString()] = _parseTimestamp(updated);
    }
    return result;
  }

  static DateTime _parseTimestamp(Object value) =>
      DateTime.parse(value.toString()).toUtc();
}
