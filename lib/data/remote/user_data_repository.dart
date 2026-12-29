/// Estado lido do Supabase para um único usuário autenticado.
class UserDataSnapshot {
  const UserDataSnapshot({
    this.collections = const <String, List<Map<String, dynamic>>>{},
    this.settings,
    this.versions = const <String, Map<String, DateTime>>{},
  });

  /// Mapeado por `DbKeys.*` (transactions, categories, accounts, ...).
  final Map<String, List<Map<String, dynamic>>> collections;

  /// Configurações do usuário em JSON camelCase (sem PIN em texto plano).
  final Map<String, dynamic>? settings;

  /// Versão (`updated_at` do servidor) por coleção e ID de registro.
  final Map<String, Map<String, DateTime>> versions;
}

/// Sinaliza que o registro remoto mudou desde a última sincronização local.
/// Nunca sobrescreve o dado mais recente silenciosamente.
class RemoteConflictException implements Exception {
  const RemoteConflictException({
    required this.collection,
    required this.ids,
    required this.remoteVersions,
  });

  final String collection;
  final List<String> ids;
  final Map<String, DateTime> remoteVersions;

  @override
  String toString() =>
      'Conflito de sincronização em $collection para ${ids.length} registro(s)';
}

/// Contrato de acesso aos dados oficiais no Supabase.
///
/// Todas as operações são estritamente vinculadas a [userId] (auth.uid()).
/// Telas nunca acessam esta interface diretamente: apenas repositórios/lojas.
abstract class UserDataRepository {
  Future<UserDataSnapshot> fetchAll(String userId);

  /// Retorna as versões confirmadas pelo servidor para os IDs enviados.
  Future<Map<String, DateTime>> upsert(
    String userId,
    String collection,
    List<Map<String, dynamic>> items, {
    Map<String, DateTime>? baseVersions,
  });

  Future<void> delete(
    String userId,
    String collection,
    List<String> ids, {
    Map<String, DateTime>? baseVersions,
  });

  Future<DateTime> saveSettings(
    String userId,
    Map<String, dynamic> settings, {
    String? pinHash,
    String? pinSalt,
  });
}
