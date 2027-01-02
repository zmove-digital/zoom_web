import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/config/supabase_config.dart';
import 'web_password_recovery_link.dart';

/// Estado do acesso ao ZOOM Web.
enum WebAccessState {
  loading,
  signedOut,
  passwordRecovery,
  trial,
  active,
  expired,
  error,
}

/// Resultado da Edge Function `check-entitlement`.
class WebEntitlement {
  const WebEntitlement({
    required this.unlocked,
    required this.isPurchased,
    required this.daysRemaining,
    required this.subscriptionStatus,
    this.trialEndsAt,
    this.subscriptionExpiresAt,
    this.purchaseToken,
    this.hasMpSubscription = false,
  });

  factory WebEntitlement.fromJson(Map<String, dynamic> json) => WebEntitlement(
    unlocked: json['unlocked'] as bool? ?? false,
    isPurchased: json['isPurchased'] as bool? ?? false,
    daysRemaining: (json['daysRemaining'] as num?)?.toInt() ?? 0,
    subscriptionStatus: json['subscriptionStatus'] as String? ?? 'expired',
    trialEndsAt: json['trialEndsAt'] as String?,
    subscriptionExpiresAt: json['subscriptionExpiresAt'] as String?,
    purchaseToken: json['purchaseToken'] as String?,
    hasMpSubscription: json['hasMpSubscription'] as bool? ?? false,
  );

  final bool unlocked;
  final bool isPurchased;
  final int daysRemaining;
  final String subscriptionStatus;
  final String? trialEndsAt;
  final String? subscriptionExpiresAt;
  final String? purchaseToken;
  final bool hasMpSubscription;
}

/// Indica se o pagamento foi realmente confirmado pelo servidor (assinatura
/// paga ativa). Nunca usa [WebEntitlement.unlocked], que também é `true`
/// enquanto o usuário está no período de teste gratuito (trial).
bool isPaymentConfirmed(WebEntitlement? entitlement) =>
    entitlement?.isPurchased == true;

/// Dados do PIX gerado pela Edge Function `create-pix-payment`.
class PixPayment {
  const PixPayment({
    required this.copiaECola,
    required this.qrCodeBase64,
    required this.paymentId,
    this.expiresAt,
  });

  factory PixPayment.fromJson(Map<String, dynamic> json) => PixPayment(
    copiaECola: json['pix_copia_e_cola'] as String? ?? '',
    qrCodeBase64: json['qr_code_base64'] as String? ?? '',
    paymentId: json['payment_id']?.toString() ?? '',
    expiresAt: json['expires_at'] as String?,
  );

  final String copiaECola;
  final String qrCodeBase64;
  final String paymentId;
  final String? expiresAt;
}

/// Controla auth + verificação de assinatura no Supabase (web only).
/// O trial de 7 dias é iniciado e validado no servidor.
class WebEntitlementController extends ChangeNotifier {
  WebEntitlementController({
    http.Client? httpClient,
    bool initialPasswordRecovery = false,
    String? initialAuthError,
  }) : _client = httpClient ?? http.Client() {
    if (isPreview) {
      state = preview == 'paywall'
          ? WebAccessState.expired
          : WebAccessState.active;
      return;
    }
    _passwordRecoveryPending = initialPasswordRecovery;
    if (initialPasswordRecovery) {
      state = WebAccessState.passwordRecovery;
    } else if (initialAuthError != null) {
      state = WebAccessState.signedOut;
      errorMessage = initialAuthError;
    }
    _authSubscription = Supabase.instance.client.auth.onAuthStateChange.listen(
      _onAuthStateChanged,
      onError: _onAuthStreamError,
    );
  }

  void _onAuthStateChanged(AuthState data) {
    if (_disposed) return;
    if (data.event == AuthChangeEvent.passwordRecovery) {
      _passwordRecoveryPending = true;
      state = WebAccessState.passwordRecovery;
      errorMessage = null;
      notifyListeners();
      return;
    }
    if (data.event == AuthChangeEvent.signedOut) {
      _passwordRecoveryPending = false;
      unawaited(refresh());
      return;
    }
    // Durante a redefinição, tokenRefreshed/userUpdated/initialSession do
    // próprio link não podem derrubar o usuário para o painel.
    if (_passwordRecoveryPending) return;
    unawaited(refresh());
  }

  void _onAuthStreamError(Object error, StackTrace stackTrace) {
    if (_disposed) return;
    debugPrint('Web auth error: $error');
    _passwordRecoveryPending = false;
    entitlement = null;
    currentPix = null;
    state = WebAccessState.signedOut;
    errorMessage = friendlyAuthStreamError(error);
    notifyListeners();
  }

  /// Modo de prévia para testar o layout sem Supabase/Mercado Pago.
  /// Ativado apenas em builds locais com:
  /// `--dart-define=ZOOM_PREVIEW=1` (app liberado) ou
  /// `--dart-define=ZOOM_PREVIEW=paywall` (tela de pagamento).
  /// Nunca usar em build de produção.
  static const String preview = String.fromEnvironment('ZOOM_PREVIEW');
  static bool get isPreview => preview.isNotEmpty;

  bool get inPreview => isPreview;

  final http.Client _client;
  StreamSubscription<AuthState>? _authSubscription;

  WebAccessState state = WebAccessState.loading;
  WebEntitlement? entitlement;
  String? errorMessage;
  bool busy = false;
  PixPayment? currentPix;
  bool _passwordRecoveryPending = false;
  bool _disposed = false;
  int _refreshSeq = 0;

  User? get user =>
      isPreview ? null : Supabase.instance.client.auth.currentUser;

  bool get showAuth => state == WebAccessState.signedOut;
  bool get showPaywall =>
      state == WebAccessState.expired || state == WebAccessState.error;
  bool get unlocked =>
      state == WebAccessState.trial || state == WebAccessState.active;

  String? get accessToken => isPreview
      ? null
      : Supabase.instance.client.auth.currentSession?.accessToken;

  Map<String, String> get _headers => <String, String>{
    'apikey': SupabaseConfig.anonKey,
    'Authorization': 'Bearer $accessToken',
    'Content-Type': 'application/json',
  };

  Future<void> refresh({bool preserveStateOnError = false}) async {
    final int seq = ++_refreshSeq;
    if (isPreview) {
      state = preview == 'paywall'
          ? WebAccessState.expired
          : WebAccessState.active;
      if (!_disposed) notifyListeners();
      return;
    }
    if (_passwordRecoveryPending) {
      state = WebAccessState.passwordRecovery;
      if (!_disposed) notifyListeners();
      return;
    }
    if (user == null) {
      entitlement = null;
      currentPix = null;
      state = WebAccessState.signedOut;
      // Manter errorMessage se houver (ex.: link expirado na abertura)
      if (!_disposed) notifyListeners();
      return;
    }

    // Se não há access token válido, a sessão ainda não está pronta.
    // Retorna early e aguarda o próximo ciclo de refresh (quando o token chegar).
    if (accessToken == null || accessToken!.isEmpty) {
      if (!_disposed) notifyListeners();
      return;
    }

    busy = true;
    errorMessage = null;
    if (!_disposed) notifyListeners();

    try {
      final http.Response response = await _client.post(
        Uri.parse(SupabaseConfig.checkEntitlementFn),
        headers: _headers,
        body: '{}',
      );
      if (_disposed || seq != _refreshSeq || _passwordRecoveryPending) {
        return;
      }
      if (response.statusCode != 200) {
        throw StateError(
          'Falha ao verificar assinatura (${response.statusCode}): ${response.body}',
        );
      }
      final Map<String, dynamic> json = _decode(response.bodyBytes);
      if (_disposed || seq != _refreshSeq || _passwordRecoveryPending) {
        return;
      }
      entitlement = WebEntitlement.fromJson(json);
      if (!entitlement!.unlocked) {
        state = WebAccessState.expired;
      } else if (entitlement!.isPurchased) {
        state = WebAccessState.active;
      } else {
        state = WebAccessState.trial;
      }
    } catch (error) {
      if (_disposed || seq != _refreshSeq || _passwordRecoveryPending) {
        return;
      }
      errorMessage = error.toString();
      if (!preserveStateOnError) {
        state = WebAccessState.error;
      }
    } finally {
      if (!_disposed && seq == _refreshSeq) {
        busy = false;
        notifyListeners();
      }
    }
  }

  Future<String?> signIn({
    required String email,
    required String password,
  }) async {
    try {
      await Supabase.instance.client.auth.signInWithPassword(
        email: email.trim(),
        password: password,
      );
      await refresh();
      return null;
    } on AuthException catch (e) {
      return _friendlyAuthError(e.message);
    } catch (e) {
      return 'Não foi possível entrar: $e';
    }
  }

  Future<String?> signUp({
    required String email,
    required String password,
  }) async {
    try {
      final AuthResponse response = await Supabase.instance.client.auth.signUp(
        email: email.trim(),
        password: password,
      );
      if (response.session == null) {
        return 'Conta criada! Confirme seu e-mail antes de entrar.';
      }
      await refresh();
      return null;
    } on AuthException catch (e) {
      return _friendlyAuthError(e.message);
    } catch (e) {
      return 'Não foi possível criar a conta: $e';
    }
  }

    Future<String?> signInWithGoogle() async {
    try {
      await Supabase.instance.client.auth.signInWithOAuth(
        OAuthProvider.google,
        redirectTo: Uri.base.origin,
      );
      return null;
    } catch (e) {
      return 'Não foi possível entrar com Google: $e';
    }
  }

  Future<String?> resetPassword({required String email}) async {
    if (isPreview) {
      return 'Recuperação de senha indisponível no modo de prévia.';
    }
    try {
      await Supabase.instance.client.auth.resetPasswordForEmail(
        email.trim(),
        redirectTo: Uri.base.origin,
      );
      return null;
    } on AuthException catch (e) {
      return _friendlyAuthError(e.message);
    } catch (e) {
      return 'Não foi possível enviar o e-mail de recuperação: $e';
    }
  }

  Future<String?> updatePassword({required String newPassword}) async {
    if (isPreview) return null;
    try {
      await Supabase.instance.client.auth.updateUser(
        UserAttributes(password: newPassword),
      );
      _passwordRecoveryPending = false;
      await refresh();
      return null;
    } on AuthException catch (e) {
      if (_passwordRecoveryPending) {
        state = WebAccessState.passwordRecovery;
        if (!_disposed) notifyListeners();
      }
      return _friendlyAuthError(e.message);
    } catch (e) {
      return 'Não foi possível atualizar a senha: $e';
    }
  }

  void clearErrorMessage() {
    if (errorMessage == null) return;
    errorMessage = null;
  }

  Future<void> signOut() async {
    if (isPreview) return;
    _passwordRecoveryPending = false;
    await Supabase.instance.client.auth.signOut();
    currentPix = null;
    entitlement = null;
    state = WebAccessState.signedOut;
    notifyListeners();
  }

  Future<void> cancelPasswordRecovery() async {
    _passwordRecoveryPending = false;
    await signOut();
  }

  /// Gera um PIX de R$ 9,90 via Edge Function `create-pix-payment`.
  Future<PixPayment?> generatePix() async {
    if (user == null) return null;
    busy = true;
    errorMessage = null;
    notifyListeners();
    try {
      final http.Response response = await _client.post(
        Uri.parse(SupabaseConfig.createPixPaymentFn),
        headers: _headers,
        body: '{}',
      );
      if (response.statusCode != 200) {
        throw StateError(
          'Não foi possível gerar o PIX (${response.statusCode}): ${response.body}',
        );
      }
      final Map<String, dynamic> json = _decode(response.bodyBytes);
      currentPix = PixPayment.fromJson(json);
      return currentPix;
    } catch (error) {
      errorMessage = error.toString();
      return null;
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  /// Verifica se o pagamento já foi confirmado no servidor (PIX ou assinatura
  /// recorrente). Retorna `true` somente quando há assinatura paga ativa.
  /// Durante o trial `entitlement.unlocked` também é `true` (acesso liberado
  /// pelo teste), então não pode ser usado para confirmar pagamento.
  Future<bool> pollPayment() async {
    await refresh(preserveStateOnError: true);
    return isPaymentConfirmed(entitlement);
  }

  /// Cria (ou reutiliza) uma assinatura mensal recorrente pendente no Mercado
  /// Pago via Edge Function `create-subscription` e retorna o `init_point`
  /// para abrir o checkout do Mercado Pago no navegador.
  Future<String?> createSubscriptionInitPoint({String? payerEmail}) async {
    if (user == null) {
      errorMessage = 'Entre na sua conta para iniciar a assinatura.';
      return null;
    }
    busy = true;
    errorMessage = null;
    notifyListeners();
    try {
      final http.Response response = await _client.post(
        Uri.parse(SupabaseConfig.createSubscriptionFn),
        headers: _headers,
        body: jsonEncode(<String, dynamic>{
          if (payerEmail != null && payerEmail.trim().isNotEmpty)
            'payer_email': payerEmail.trim(),
        }),
      );
      if (response.statusCode != 200) {
        String message =
            'Não foi possível iniciar a assinatura (${response.statusCode})';
        try {
          final Map<String, dynamic> json = _decode(response.bodyBytes);
          final Object? serverError = json['error'];
          if (serverError is String && serverError.trim().isNotEmpty) {
            message = serverError;
          }
        } catch (_) {
          // Mantém a mensagem padrão caso o corpo não seja JSON.
        }
        throw StateError(message);
      }
      final Map<String, dynamic> json = _decode(response.bodyBytes);
      final String? initPoint = json['init_point'] as String?;
      if (initPoint == null || initPoint.trim().isEmpty) {
        throw StateError('Mercado Pago não retornou o link de assinatura.');
      }
      return initPoint;
    } catch (error) {
      errorMessage = error.toString().replaceFirst('Bad state: ', '');
      return null;
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  void clearCurrentPix() {
    if (currentPix == null) return;
    currentPix = null;
    notifyListeners();
  }

  Map<String, dynamic> _decode(List<int> bodyBytes) {
    final Object? decoded = jsonDecode(utf8.decode(bodyBytes));
    return Map<String, dynamic>.from(decoded as Map);
  }

  String _friendlyAuthError(String message) =>
      friendlyAuthExceptionMessage(message);

  @override
  void dispose() {
    _disposed = true;
    _authSubscription?.cancel();
    _client.close();
    super.dispose();
  }
}
