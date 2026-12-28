import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/config/supabase_config.dart';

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
  });

  factory WebEntitlement.fromJson(Map<String, dynamic> json) => WebEntitlement(
    unlocked: json['unlocked'] as bool? ?? false,
    isPurchased: json['isPurchased'] as bool? ?? false,
    daysRemaining: (json['daysRemaining'] as num?)?.toInt() ?? 0,
    subscriptionStatus: json['subscriptionStatus'] as String? ?? 'expired',
    trialEndsAt: json['trialEndsAt'] as String?,
    subscriptionExpiresAt: json['subscriptionExpiresAt'] as String?,
    purchaseToken: json['purchaseToken'] as String?,
  );

  final bool unlocked;
  final bool isPurchased;
  final int daysRemaining;
  final String subscriptionStatus;
  final String? trialEndsAt;
  final String? subscriptionExpiresAt;
  final String? purchaseToken;
}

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
    paymentId: (json['payment_id'] as num?)?.toInt() ?? 0,
    expiresAt: json['expires_at'] as String?,
  );

  final String copiaECola;
  final String qrCodeBase64;
  final int paymentId;
  final String? expiresAt;
}

/// Controla auth + verificação de assinatura no Supabase (web only).
/// O trial de 7 dias é iniciado e validado no servidor.
class WebEntitlementController extends ChangeNotifier {
  WebEntitlementController({http.Client? httpClient})
    : _client = httpClient ?? http.Client() {
    if (isPreview) {
      state = preview == 'paywall'
          ? WebAccessState.expired
          : WebAccessState.active;
      return;
    }
    _authSubscription = Supabase.instance.client.auth.onAuthStateChange.listen((
      AuthState data,
    ) {
      if (data.event == AuthChangeEvent.passwordRecovery) {
        _passwordRecoveryPending = true;
        state = WebAccessState.passwordRecovery;
        errorMessage = null;
        notifyListeners();
        return;
      }
      unawaited(refresh());
    });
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
    'Authorization': 'Bearer ${accessToken ?? SupabaseConfig.anonKey}',
    'Content-Type': 'application/json',
  };

  Future<void> refresh() async {
    if (isPreview) {
      state = preview == 'paywall'
          ? WebAccessState.expired
          : WebAccessState.active;
      notifyListeners();
      return;
    }
    if (_passwordRecoveryPending) {
      state = WebAccessState.passwordRecovery;
      notifyListeners();
      return;
    }
    if (user == null) {
      entitlement = null;
      currentPix = null;
      state = WebAccessState.signedOut;
      notifyListeners();
      return;
    }

    busy = true;
    errorMessage = null;
    notifyListeners();

    try {
      final http.Response response = await _client.post(
        Uri.parse(SupabaseConfig.checkEntitlementFn),
        headers: _headers,
        body: '{}',
      );
      if (response.statusCode != 200) {
        throw StateError(
          'Falha ao verificar assinatura (${response.statusCode}): ${response.body}',
        );
      }
      final Map<String, dynamic> json = _decode(response.bodyBytes);
      entitlement = WebEntitlement.fromJson(json);
      if (!entitlement!.unlocked) {
        state = WebAccessState.expired;
      } else if (entitlement!.isPurchased) {
        state = WebAccessState.active;
      } else {
        state = WebAccessState.trial;
      }
    } catch (error) {
      errorMessage = error.toString();
      state = WebAccessState.error;
    } finally {
      busy = false;
      notifyListeners();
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
      return 'N?o foi poss?vel entrar com Google: $e';
    }
  }

  Future<String?> resetPassword({required String email}) async {
    if (isPreview) {
      return 'Recupera??o de senha indispon?vel no modo de pr?via.';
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
      return 'N?o foi poss?vel enviar o e-mail de recupera??o: $e';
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
      return _friendlyAuthError(e.message);
    } catch (e) {
      return 'N?o foi poss?vel atualizar a senha: $e';
    }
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

  /// Verifica se o pagamento PIX já foi confirmado pelo webhook.
  Future<bool> pollPayment() async {
    await refresh();
    return unlocked;
  }

  Map<String, dynamic> _decode(List<int> bodyBytes) {
    final Object? decoded = jsonDecode(utf8.decode(bodyBytes));
    return Map<String, dynamic>.from(decoded as Map);
  }

    String _friendlyAuthError(String message) {
    final String lower = message.toLowerCase();
    if (lower.contains('invalid login credentials')) {
      return 'E-mail ou senha incorretos.';
    }
    if (lower.contains('email not confirmed')) {
      return 'Confirme seu e-mail antes de entrar.';
    }
    if (lower.contains('user already registered')) {
      return 'Este e-mail j? tem conta. Fa?a login.';
    }
    if (lower.contains('password should be at least')) {
      return 'A senha deve ter pelo menos 6 caracteres.';
    }
    if (lower.contains('same password')) {
      return 'A nova senha deve ser diferente da senha atual.';
    }
    if (lower.contains('otp') && lower.contains('expired')) {
      return 'O link de recupera??o expirou. Solicite um novo e-mail.';
    }
    return message;
  }

  @override
  void dispose() {
    _authSubscription?.cancel();
    _client.close();
    super.dispose();
  }
}
