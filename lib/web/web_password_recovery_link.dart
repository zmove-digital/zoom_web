import 'package:supabase_flutter/supabase_flutter.dart' show AuthException;

import 'web_raw_launch_url.dart'
    if (dart.library.js_interop) 'web_raw_launch_url_web.dart';

/// Resultado da inspeção feita ANTES de `Supabase.initialize`.
///
/// No `supabase_flutter` 2.18 / `gotrue` 2.27:
/// - O `ReplaySubject` de `onAuthStateChange` só guarda o último evento e o
///   entrega de forma assíncrona para novos listeners.
/// - `Supabase.initialize` já processa e limpa a URL (`getSessionFromUrl` +
///   `clearAuthUrlParameters`) e consome o `code-verifier` PKCE do storage.
/// - A `SplashScreen` só monta `_Root` (e cria o `WebEntitlementController`)
///   depois de ~2,9 s, tempo em que `passwordRecovery` já pode ter sido
///   substituído por `tokenRefreshed`/`initialSession` ou perdido na fila.
///
/// Por isso capturamos as evidências de recuperação antes de inicializar o SDK.
class WebAuthLaunchInfo {
  const WebAuthLaunchInfo({
    this.isPasswordRecovery = false,
    this.authErrorMessage,
  });

  final bool isPasswordRecovery;
  final String? authErrorMessage;
}

/// Chave usada pelo `gotrue` (`Constants.defaultStorageKey` + sufixo) via
/// `SharedPreferences` para guardar `<codeVerifier>/<eventName>` no PKCE.
const String kSupabasePkceVerifierStorageKey =
    'supabase.auth.token-code-verifier';

Map<String, String> _safeSplitQuery(String raw) {
  if (raw.isEmpty) return const <String, String>{};
  try {
    return Uri.splitQueryString(raw);
  } on FormatException {
    return const <String, String>{};
  }
}

/// Junta parâmetros de callback do Supabase Auth vindos da query e/ou fragmento.
Map<String, String> authCallbackParameters(Uri uri) {
  final Map<String, String> merged = <String, String>{
    ..._safeSplitQuery(uri.fragment),
  };
  final int queryInsideFragment = uri.fragment.indexOf('?');
  if (queryInsideFragment >= 0 &&
      queryInsideFragment + 1 < uri.fragment.length) {
    merged.addAll(
      _safeSplitQuery(uri.fragment.substring(queryInsideFragment + 1)),
    );
  }
  merged.addAll(uri.queryParameters);
  return merged;
}

/// Detecta callback de recuperação de senha (`type=recovery` implícito ou
/// verifier PKCE com sufixo `/passwordRecovery`) ou erro de link expirado/inválido.
WebAuthLaunchInfo detectWebAuthLaunch(
  Uri uri, {
  String? pkceCodeVerifier,
}) {
  final Map<String, String> params = authCallbackParameters(uri);

  final String? error = params['error'];
  final String? errorCode = params['error_code'];
  final String? errorDescription = params['error_description'];
  if (error != null || errorCode != null || errorDescription != null) {
    return WebAuthLaunchInfo(
      authErrorMessage: friendlyAuthCallbackError(
        error: error,
        errorCode: errorCode,
        errorDescription: errorDescription,
      ),
    );
  }

  final bool implicitRecovery = params['type'] == 'recovery';
  final bool pkceRecovery = params['code'] != null &&
      pkceCodeVerifier != null &&
      pkceCodeVerifier.split('/').last.trim() == 'passwordRecovery';

  return WebAuthLaunchInfo(
    isPasswordRecovery: implicitRecovery || pkceRecovery,
  );
}

/// Captura a URL bruta (com hash) que foi salva no `index.html` ANTES do
/// Flutter carregar. Isso evita que o `clearAuthUrlParameters` do
/// `supabase_flutter` remova os parâmetros de autenticação (`type`, `error`,
/// etc.) antes que a gente possa inspecioná-los.
Uri getRawLaunchUri() {
  try {
    final raw = getRawLaunchUrlFromJs();
    if (raw != null && raw.isNotEmpty) {
      return Uri.parse(raw);
    }
  } catch (_) {
    // Ignorar erros de parsing
  }
  return Uri.base;
}

/// Mensagem amigável quando `/auth/v1/verify` redireciona de volta com erro
/// (`error=access_denied&error_code=otp_expired&...`).
String friendlyAuthCallbackError({
  String? error,
  String? errorCode,
  String? errorDescription,
}) {
  final String blob =
      '${error ?? ''} ${errorCode ?? ''} ${errorDescription ?? ''}'
          .toLowerCase();
  if (blob.contains('otp_expired') ||
      blob.contains('expired') ||
      (blob.contains('invalid') && blob.contains('token')) ||
      blob.contains('access_denied')) {
    return 'O link de recuperação expirou ou já foi usado. Clique em '
        '"Esqueci minha senha!" para receber um novo link.';
  }
  final String desc = (errorDescription ?? '').trim();
  if (desc.isNotEmpty) {
    return 'Não foi possível abrir o link: $desc';
  }
  return 'Não foi possível abrir o link de autenticação. '
      'Tente entrar ou solicite um novo link.';
}

/// Traduz erros emitidos no stream de autenticação do `gotrue` (ex.: link PKCE
/// aberto em outro navegador sem o `code-verifier`, ou token expirado).
String friendlyAuthStreamError(Object error) {
  final String message =
      error is AuthException ? error.message : error.toString();
  final String lower = message.toLowerCase();

  if (lower.contains('code verifier could not be found')) {
    return 'Por segurança, o link de senha precisa ser aberto no mesmo navegador '
        'em que você pediu a redefinição. Abra este e-mail nesse navegador ou '
        'clique em "Esqueci minha senha!" aqui para receber outro link.';
  }
  if (lower.contains('otp_expired') ||
      (lower.contains('expired') &&
          (lower.contains('token') || lower.contains('otp'))) ||
      lower.contains('invalid refresh token') ||
      lower.contains('refresh token not found')) {
    return 'O link de recuperação expirou ou já foi usado. Clique em '
        '"Esqueci minha senha!" para receber um novo link.';
  }
  return friendlyAuthExceptionMessage(message);
}

/// Mensagens amigáveis de `AuthException` compartilhadas pelo controller.
String friendlyAuthExceptionMessage(String message) {
  final String lower = message.toLowerCase();
  if (lower.contains('invalid login credentials')) {
    return 'E-mail ou senha incorretos.';
  }
  if (lower.contains('email not confirmed')) {
    return 'Confirme seu e-mail antes de entrar.';
  }
  if (lower.contains('user already registered')) {
    return 'Este e-mail já tem conta. Faça login.';
  }
  if (lower.contains('password should be at least')) {
    return 'A senha deve ter pelo menos 6 caracteres.';
  }
  if (lower.contains('same password')) {
    return 'A nova senha deve ser diferente da senha atual.';
  }
  if (lower.contains('session_missing') ||
      lower.contains('session missing') ||
      lower.contains('auth session missing')) {
    return 'Sua sessão de recuperação expirou. Peça um novo link clicando em '
        '"Esqueci minha senha!".';
  }
  if (lower.contains('code verifier could not be found')) {
    return 'Abra o link no mesmo navegador onde pediu a redefinição, ou peça um '
        'novo link neste navegador.';
  }
  if (lower.contains('otp') &&
      (lower.contains('expired') || lower.contains('invalid'))) {
    return 'O link de recuperação expirou. Solicite um novo e-mail.';
  }
  return message;
}
