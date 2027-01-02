import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:provider/provider.dart';

import 'core/theme/app_theme.dart';
import 'data/sync/user_data_store.dart';
import 'services/entitlement_service.dart';
import 'state/settings_controller.dart';
import 'screens/onboarding/onboarding_screen.dart';
import 'screens/paywall/paywall_screen.dart';
import 'screens/shell/app_shell.dart';
import 'screens/splash/splash_screen.dart';
import 'web/desktop/desktop_shell.dart';
import 'web/web_auth_screen.dart';
import 'web/web_entitlement_controller.dart';
import 'web/web_paywall_screen.dart';
import 'web/web_reminder_watcher.dart';
import 'web/web_reset_password_screen.dart';

class ZoomApp extends StatelessWidget {
  const ZoomApp({super.key});

  @override
  Widget build(BuildContext context) {
    final SettingsController settings = context.watch<SettingsController>();

    return MaterialApp(
      title: 'ZOOM',
      debugShowCheckedModeBanner: false,
      locale: const Locale('pt', 'BR'),
      supportedLocales: const <Locale>[Locale('pt', 'BR')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: AppTheme.build(settings.settings, Brightness.light),
      darkTheme: AppTheme.build(settings.settings, Brightness.dark),
      themeMode: settings.themeMode,
      home: const SplashScreen(child: _Root()),
    );
  }
}

class _Root extends StatelessWidget {
  const _Root();

  @override
  Widget build(BuildContext context) {
    final SettingsController settings = context.watch<SettingsController>();
    final EntitlementService entitlement = context.watch<EntitlementService>();

    bool inPreview = false;
    if (kIsWeb) {
      final WebEntitlementController web =
          context.watch<WebEntitlementController>();
      inPreview = web.inPreview;
      final UserDataStore? store = context.watch<UserDataStore?>();
      switch (web.state) {
        case WebAccessState.loading:
          return const _WebLoading(message: 'Carregando ZOOM...');
        case WebAccessState.signedOut:
          return const WebAuthScreen();
        case WebAccessState.passwordRecovery:
          return const WebResetPasswordScreen();
        case WebAccessState.expired:
        case WebAccessState.error:
          return const WebPaywallScreen();
        case WebAccessState.trial:
        case WebAccessState.active:
          if (inPreview) break;
          if (store == null) break;
          final String? uid = web.user?.id;
          // Nunca exibir dados antes de confirmar o dono da sessão.
          if (uid == null || !store.isBound || store.userId != uid) {
            return const _WebLoading(message: 'Preparando sua conta segura...');
          }
          if (store.loading) {
            return const _WebLoading(message: 'Sincronizando seus dados...');
          }
          if (store.lastError != null) {
            return _WebSyncError(message: store.lastError!);
          }
          if (!store.hasLoadedSnapshot) {
            return const _WebLoading(message: 'Sincronizando seus dados...');
          }
          break;
      }
    }

    // Aguarda carregar configurações antes de verificar onboarding/paywall
    if (!settings.settingsLoaded) {
      return const _WebLoading(message: 'Carregando configurações...');
    }

    // Onboarding apenas na primeira utilização (antes de onboardingDone).
    final Widget afterOnboarding = !inPreview && !settings.settings.onboardingDone
        ? const OnboardingScreen()
        : (entitlement.showPaywall
            ? const PaywallScreen()
            : (kIsWeb
                ? const WebReminderWatcher(child: DesktopShell())
                : const AppShell()));

    return afterOnboarding;
  }
}


class _WebSyncError extends StatelessWidget {
  const _WebSyncError({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final WebEntitlementController web = context.read<WebEntitlementController>();
    final UserDataStore? store = context.read<UserDataStore?>();
    final String? uid = web.user?.id;
    return Scaffold(
      backgroundColor: const Color(0xFF080911),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                const Icon(Icons.cloud_off_rounded, color: Color(0xFF8B5CF6), size: 42),
                const SizedBox(height: 16),
                const Text(
                  'Não foi possível carregar seus dados',
                  style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w700),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 10),
                Text(
                  message,
                  style: const TextStyle(color: Colors.white70),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 20),
                FilledButton(
                  onPressed: uid == null || store == null ? null : () => store.bindUser(uid),
                  child: const Text('Tentar novamente'),
                ),
                const SizedBox(height: 8),
                TextButton(
                  onPressed: web.signOut,
                  child: const Text('Sair'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _WebLoading extends StatelessWidget {
  const _WebLoading({this.message = 'Carregando ZOOM...'});

  final String message;

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: const Color(0xFF080911),
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Image.asset(
                'assets/branding/logo.png',
                width: 72,
                height: 72,
                fit: BoxFit.contain,
              ),
              const SizedBox(height: 20),
              const SizedBox(
                width: 28,
                height: 28,
                child: CircularProgressIndicator(strokeWidth: 2.5),
              ),
              const SizedBox(height: 16),
              Text(
                message,
                style: const TextStyle(color: Colors.white70),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      );
}
