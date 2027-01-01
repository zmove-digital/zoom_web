import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:provider/provider.dart';

import 'core/constants.dart';
import 'core/theme/app_theme.dart';
import 'data/sync/data_store_port.dart';
import 'data/sync/user_data_store.dart';
import 'services/entitlement_service.dart';
import 'state/agenda_controller.dart';
import 'state/finance_controller.dart';
import 'state/reminder_controller.dart';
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

/// Widget que restaura os dados padrão (seed) na primeira execução do usuário.
/// Carrega o backup embutido em assets/seed/default_backup.json e aplica via DataStorePort.
/// Executa quando o usuário não tem dados financeiros (contas/categorias/lançamentos vazios)
/// OU quando onboardingDone == false.
class _InitialDataRestore extends StatefulWidget {
  const _InitialDataRestore({required this.child});

  final Widget child;

  @override
  State<_InitialDataRestore> createState() => _InitialDataRestoreState();
}

class _InitialDataRestoreState extends State<_InitialDataRestore> {
  bool _restoring = false;
  String _error = '';

  @override
  void initState() {
    super.initState();
    _maybeRestore();
  }

  Future<void> _maybeRestore() async {
    final SettingsController settings = context.read<SettingsController>();
    final DataStorePort store = context.read<DataStorePort>();

    // Verifica se o usuário já tem dados financeiros
    final bool hasAccounts = store.listOf(DbKeys.accounts).isNotEmpty;
    final bool hasCategories = store.listOf(DbKeys.categories).isNotEmpty;
    final bool hasTransactions = store.listOf(DbKeys.transactions).isNotEmpty;
    final bool hasFinancialData = hasAccounts || hasCategories || hasTransactions;

    debugPrint('[SeedRestore] hasAccounts=$hasAccounts, hasCategories=$hasCategories, hasTransactions=$hasTransactions, onboardingDone=${settings.settings.onboardingDone}');

    // Só restaura se NÃO tem dados financeiros OU onboardingDone == false
    if (hasFinancialData && settings.settings.onboardingDone) {
      debugPrint('[SeedRestore] SKIP: user already has financial data and onboardingDone=true');
      return;
    }

    setState(() {
      _restoring = true;
      _error = '';
    });

    try {
      // Carrega o backup padrão do asset
      debugPrint('[SeedRestore] Loading asset...');
      final String raw = await rootBundle.loadString('assets/seed/default_backup.json');
      debugPrint('[SeedRestore] Asset loaded, length=${raw.length}');
      final Map<String, dynamic> decoded = jsonDecode(raw) as Map<String, dynamic>;
      final Object? data = decoded['data'];
      if (data is! Map) {
        throw FormatException('Formato de backup inválido: chave "data" ausente');
      }
      debugPrint('[SeedRestore] Backup data keys: ${data.keys.toList()}');

      // Restaura os dados (contas, categorias, transações, metas, etc.)
      debugPrint('[SeedRestore] Calling restoreSnapshot...');
      await store.restoreSnapshot(data.cast<String, dynamic>());
      debugPrint('[SeedRestore] restoreSnapshot completed');

      // Força reload dos controllers para pegar os dados restaurados
      debugPrint('[SeedRestore] Reloading controllers...');
      final FinanceController finance = context.read<FinanceController>();
      final AgendaController agenda = context.read<AgendaController>();
      final ReminderController reminders = context.read<ReminderController>();
      finance.reloadFromStore();
      agenda.reloadFromStore();
      reminders.reloadFromStore();
      debugPrint('[SeedRestore] Controllers reloaded');

      // Verifica se os dados foram restaurados
      final int accCount = store.listOf(DbKeys.accounts).length;
      final int catCount = store.listOf(DbKeys.categories).length;
      final int txCount = store.listOf(DbKeys.transactions).length;
      debugPrint('[SeedRestore] After restore: accounts=$accCount, categories=$catCount, transactions=$txCount');

      // Marca onboarding como concluído
      await settings.setOnboardingDone(true);
      debugPrint('[SeedRestore] onboardingDone set to true');
    } catch (e, st) {
      _error = 'Falha ao preparar dados iniciais: $e';
      debugPrint('[SeedRestore] ERROR: $e\n$st');
      // Em caso de erro, prossegue mesmo assim para não travar o app
    } finally {
      if (mounted) {
        setState(() => _restoring = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_restoring) {
      return const _WebLoading(message: 'Preparando seus dados iniciais...');
    }
    if (_error.isNotEmpty) {
      return _WebSyncError(message: _error);
    }
    return widget.child;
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

    // Wrapper que restaura dados padrão na primeira vez
    final Widget afterOnboarding = !inPreview && !settings.settings.onboardingDone
        ? const OnboardingScreen()
        : (entitlement.showPaywall
            ? const PaywallScreen()
            : (kIsWeb
                ? const WebReminderWatcher(child: DesktopShell())
                : const AppShell()));

    return _InitialDataRestore(child: afterOnboarding);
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
