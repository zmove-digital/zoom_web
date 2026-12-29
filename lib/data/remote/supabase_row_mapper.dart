import '../../core/constants.dart';

/// Conversão entre o JSON do modelo (camelCase, usado no cache/backup) e as
/// linhas snake_case das tabelas Supabase.
///
/// O `user_id` jamais é lido do modelo: ele é sempre injetado a partir da
/// sessão autenticada e validado novamente pelas políticas RLS no PostgreSQL.
class SupabaseRowMapper {
  const SupabaseRowMapper();

  static const Map<String, String> collections = <String, String>{
    DbKeys.transactions: 'zoom_transactions',
    DbKeys.categories: 'zoom_categories',
    DbKeys.accounts: 'zoom_accounts',
    DbKeys.budgets: 'zoom_budgets',
    DbKeys.goals: 'zoom_goals',
    DbKeys.agenda: 'zoom_agenda_entries',
    DbKeys.reminders: 'zoom_reminders',
  };

  static const String goalContributionsTable = 'zoom_goal_contributions';
  static const String settingsTable = 'zoom_settings';

  static const Map<String, String> _specialColumns = <String, String>{
    'limit': 'limit_amount',
    'dateTime': 'date_time',
  };

  static const Set<String> _dateColumns = <String>{
    'date',
    'createdAt',
    'updatedAt',
    'deadline',
    'dateTime',
    'lastBackupAt',
    'pinLockedUntil',
  };

  static const Set<String> _excludedFromRemoteSettings = <String>{'pin'};

  /// Converte uma lista de modelos de uma coleção em linhas por tabela remota.
  /// Metas geram também linhas em `zoom_goal_contributions`.
  Map<String, List<Map<String, dynamic>>> toRemoteRows(
    String collection,
    String userId,
    List<Map<String, dynamic>> items,
  ) {
    final String? table = collections[collection];
    if (table == null) {
      throw ArgumentError('Coleção sem tabela Supabase: $collection');
    }
    final Map<String, List<Map<String, dynamic>>> result =
        <String, List<Map<String, dynamic>>>{
          table: <Map<String, dynamic>>[],
        };
    final List<Map<String, dynamic>> contributions =
        <Map<String, dynamic>>[];

    for (final Map<String, dynamic> item in items) {
      final Map<String, dynamic> row = _toSnakeRow(item);
      row['user_id'] = userId;
      result[table]!.add(row);

      if (collection == DbKeys.goals) {
        final Object? nested = item['contributions'];
        if (nested is List) {
          for (final Object? entry in nested) {
            if (entry is! Map) continue;
            final Map<String, dynamic> c = entry.cast<String, dynamic>();
            final Map<String, dynamic> row = _toSnakeRow(c);
            row['user_id'] = userId;
            row['goal_id'] = item['id'];
            contributions.add(row);
          }
        }
      }
    }
    if (contributions.isNotEmpty) {
      result[goalContributionsTable] = contributions;
    }
    return result;
  }

  /// Reconstrói modelos camelCase a partir das tabelas remotas.
  /// Para metas, [remoteRows] deve conter `zoom_goals` e
  /// `zoom_goal_contributions`.
  List<Map<String, dynamic>> fromRemoteRows(
    String collection,
    Map<String, List<Map<String, dynamic>>> remoteRows,
  ) {
    final String? table = collections[collection];
    if (table == null) {
      throw ArgumentError('Coleção sem tabela Supabase: $collection');
    }
    final Map<String, List<Map<String, dynamic>>> contributionsByGoal =
        <String, List<Map<String, dynamic>>>{};
    if (collection == DbKeys.goals) {
      for (final Map<String, dynamic> row in
          remoteRows[goalContributionsTable] ?? const <Map<String, dynamic>>[]) {
        final String goalId = row['goal_id'] as String? ?? '';
        final Map<String, dynamic> model = _fromSnakeRow(row)
          ..remove('goalId');
        contributionsByGoal.putIfAbsent(goalId, () => <Map<String, dynamic>>[])
            .add(model);
      }
    }
    final List<Map<String, dynamic>> result = <Map<String, dynamic>>[];
    for (final Map<String, dynamic> row in remoteRows[table] ??
        const <Map<String, dynamic>>[]) {
      final Map<String, dynamic> model = _fromSnakeRow(row)
        ..remove('userId');
      if (collection == DbKeys.goals) {
        model['contributions'] =
            contributionsByGoal[model['id']] ?? <Map<String, dynamic>>[];
      }
      result.add(model);
    }
    return result;
  }

  Map<String, dynamic> toRemoteSettings(
    String userId,
    Map<String, dynamic> settings, {
    String? pinHash,
    String? pinSalt,
  }) {
    final Map<String, dynamic> row = _toSnakeRow(settings);
    row.remove('pin');
    row['user_id'] = userId;
    row['pin_hash'] = pinHash ?? settings['pinHash'];
    row['pin_salt'] = pinSalt ?? settings['pinSalt'];
    if (row['pin_hash'] == null) row.remove('pin_hash');
    if (row['pin_salt'] == null) row.remove('pin_salt');
    return row;
  }

  Map<String, dynamic> fromRemoteSettings(Map<String, dynamic> row) {
    final Map<String, dynamic> settings = _fromSnakeRow(row)..remove('userId');
    // PIN em texto plano nunca sai do dispositivo; apenas o hash com salt.
    settings['pin'] = '';
    return settings;
  }

  static String columnFor(String camelKey) =>
      _specialColumns[camelKey] ?? _toSnake(camelKey);

  static String _toSnake(String value) {
    final String snake = value
        .replaceAllMapped(
          RegExp(r'([a-z0-9])([A-Z])'),
          (Match m) => '${m.group(1)}_${m.group(2)}',
        )
        .toLowerCase();
    return snake;
  }

  static Map<String, dynamic> _toSnakeRow(Map<String, dynamic> model) {
    final Map<String, dynamic> row = <String, dynamic>{};
    model.forEach((String key, dynamic value) {
      if (value == null || _excludedFromRemoteSettings.contains(key)) return;
      // updated_at é de autoria exclusiva do servidor (trigger).
      if (key == 'updatedAt' || key == 'contributions') return;
      final String column = columnFor(key);
      if (_dateColumns.contains(key) && value is String) {
        final DateTime? parsed = DateTime.tryParse(value);
        row[column] = parsed == null ? value : parsed.toUtc().toIso8601String();
      } else {
        row[column] = value;
      }
    });
    return row;
  }

  static Map<String, dynamic> _fromSnakeRow(Map<String, dynamic> row) {
    final Map<String, dynamic> model = <String, dynamic>{};
    final Map<String, String> reverseSpecial = <String, String>{
      for (final MapEntry<String, String> e in _specialColumns.entries)
        e.value: e.key,
    };
    row.forEach((String column, dynamic value) {
      if (column == 'user_id' || value == null) return;
      final String key = reverseSpecial[column] ?? _snakeToCamel(column);
      if (_dateColumns.contains(key) && value is String) {
        final DateTime? parsed = DateTime.tryParse(value);
        model[key] = parsed == null ? value : parsed.toLocal().toIso8601String();
      } else {
        model[key] = value;
      }
    });
    return model;
  }

  static String _snakeToCamel(String value) {
    final List<String> parts = value.split('_');
    if (parts.isEmpty) return value;
    final StringBuffer buffer = StringBuffer(parts.first);
    for (int i = 1; i < parts.length; i++) {
      if (parts[i].isEmpty) continue;
      buffer.write(parts[i][0].toUpperCase());
      buffer.write(parts[i].substring(1));
    }
    return buffer.toString();
  }
}
