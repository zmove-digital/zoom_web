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
import 'screens/lock/lock_screen.dart';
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

    if (kIsWeb) {
      final WebEntitlementController web =
          context.watch<WebEntitlementController>();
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
          if (store == null) break;
          final String? uid = web.user?.id;
          // Nunca exibir dados antes de confirmar o dono da sess?o.
          if (uid == null || !store.isBound || store.userId != uid) {
            return const _WebLoading(message: 'Preparando sua conta segura...');
          }
          if (store.loading) {
            return const _WebLoading(message: 'Sincronizando seus dados...');
          }
          if (!store.isMigrationDone(uid) && store.hasLocalData) {
            return _LocalMigrationGate(userId: uid);
          }
          break;
      }
    }

    if (!settings.settings.onboardingDone) {
      return const OnboardingScreen();
    }
    if (entitlement.showPaywall) {
      return const PaywallScreen();
    }
    if (settings.settings.pinEnabled && settings.settings.pin.isNotEmpty) {
      return const LockScreen();
    }
    if (kIsWeb) {
      return const WebReminderWatcher(child: DesktopShell());
    }
    return const AppShell();
  }
}

class _LocalMigrationGate extends StatefulWidget {
  const _LocalMigrationGate({required this.userId});

  final String userId;

  @override
  State<_LocalMigrationGate> createState() => _LocalMigrationGateState();
}

class _LocalMigrationGateState extends State<_LocalMigrationGate> {
  bool _running = false;
  String? _error;

  Future<void> _migrate() async {
    final UserDataStore store = context.read<UserDataStore>();
    setState(() {
      _running = true;
      _error = null;
    });
    try {
      await store.migrateLocalToRemote(userId: widget.userId);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString().replaceFirst('StateError: ', '');
      });
    } finally {
      if (mounted) {
        setState(() {
          _running = false;
        });
      }
    }
  }

  Future<void> _logout() async {
    await context.read<WebEntitlementController>().signOut();
  }

  @override
  Widget build(BuildContext context) {
    final UserDataStore store = context.watch<UserDataStore>();
    return Scaffold(
      backgroundColor: const Color(0xFF080911),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Card(
            margin: const EdgeInsets.all(24),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  const Text(
                    'Encontramos dados locais neste dispositivo',
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Para proteger sua privacidade, o ZOOM n?o associa dados locais automaticamente ? conta logada. '
                    'Se estes dados pertencem a esta conta, confirme a migra??o para o Supabase. '
                    'Nada ser? apagado antes da confirma??o de salvamento no servidor.',
                  ),
                  const SizedBox(height: 16),
                  if (store.migratingLocal || _running)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 8),
                      child: Row(
                        children: <Widget>[
                          SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                          SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              'Migrando e confirmando no servidor...',
                            ),
                          ),
                        ],
                      ),
                    ),
                  if (_error != null) ...<Widget>[
                    const SizedBox(height: 8),
                    Text(
                      _error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ],
                  const SizedBox(height: 20),
                  Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    children: <Widget>[
                      FilledButton(
                        onPressed: (_running || store.migratingLocal)
                            ? null
                            : _migrate,
                        child: const Text('Migrar estes dados para esta conta'),
                      ),
                      OutlinedButton(
                        onPressed: (_running || store.migratingLocal)
                            ? null
                            : _logout,
                        child: const Text('Sair e usar outra conta'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Se estes dados forem de outra pessoa, saia e entre com a conta correta antes de migrar.',
                    style: TextStyle(fontSize: 12),
                  ),
                ],
              ),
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
              const Text(
                'Z',
                style: TextStyle(
                  color: Color(0xFF8B5CF6),
                  fontSize: 48,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 0.5,
                ),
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
