import 'user_data_store.dart';

/// Serializa o ciclo de bind da sessão (login, logout, troca de conta e
/// renovação de token), garantindo que resultados de sessões antigas nunca
/// alterem o estado da sessão atual.
class SessionBindCoordinator {
  SessionBindCoordinator(
    this._store, {
    String? Function()? currentUserId,
    void Function()? onReload,
    Future<void> Function()? onReschedule,
  })  : _currentUserId = currentUserId,
        _onReload = onReload,
        _onReschedule = onReschedule;

  final UserDataStore _store;
  final String? Function()? _currentUserId;
  final void Function()? _onReload;
  final Future<void> Function()? _onReschedule;

  String? _lastUserId;
  int _generation = 0;
  Future<void> _tail = Future<void>.value();

  /// Enfileira um bind. Chamadas concorrentes são executadas em ordem, mas
  /// apenas a geração mais recente produz efeito no store e nos controllers.
  Future<void> bind(String? userId) {
    final int token = ++_generation;
    final bool sameSession = userId != null &&
        _lastUserId == userId &&
        _store.userId == userId &&
        _store.hasLoadedSnapshot &&
        _store.lastError == null;

    if (!sameSession) {
      // Invalidação imediata: nenhuma tela deve continuar exibindo dados da
      // conta anterior enquanto o novo bind aguarda a vez na fila.
      _store.signOut();
    }

    final Future<void> result = _tail
        .catchError((Object _) {})
        .then((_) => _bind(token, userId));
    _tail = result;
    return result;
  }

  Future<void> _bind(int token, String? userId) async {
    if (token != _generation) return;
    final String? current = _currentUserId?.call();
    if (current != null && current != userId) return;

    if (userId == null) {
      _lastUserId = null;
      await _store.signOut();
      if (!_isCurrent(token)) return;
      _onReload?.call();
      return;
    }

    final bool sameSession = _lastUserId == userId &&
        _store.userId == userId &&
        _store.hasLoadedSnapshot &&
        _store.lastError == null;
    if (!sameSession) {
      await _store.signOut();
      if (token != _generation) return;
      final String? current = _currentUserId?.call();
      if (current != null && current != userId) return;
      _onReload?.call();
    }

    _lastUserId = userId;
    await _store.bindUser(userId);
    if (!_isCurrent(token, expectedUserId: userId)) return;
    _onReload?.call();
    await _onReschedule?.call();
  }

  /// Renovação de token não recarrega dados de forma cega nem rebinda:
  /// apenas sincroniza controllers se a sessão atual estiver íntegra.
  Future<void> onTokenRefreshed() async {
    final String? uid = _currentUserId?.call() ?? _lastUserId;
    if (uid == null || _lastUserId != uid || _store.userId != uid) return;
    if (_store.loading || !_store.hasLoadedSnapshot) return;
    _onReload?.call();
  }

  bool _isCurrent(int token, {String? expectedUserId}) {
    if (token != _generation) return false;
    if (expectedUserId != null && _store.userId != expectedUserId) return false;
    final String? current = _currentUserId?.call();
    if (current != null && current != _store.userId) return false;
    return true;
  }
}
