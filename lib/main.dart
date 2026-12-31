import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:intl/date_symbol_data_local.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app.dart';
import 'core/config/supabase_config.dart';
import 'data/remote/supabase_user_data_repository.dart';
import 'data/sync/data_store_port.dart';
import 'data/sync/session_bind_coordinator.dart';
import 'data/sync/user_data_store.dart';
import 'services/backup_service.dart';
import 'services/entitlement_service.dart';
import 'services/media_service.dart';
import 'services/notification_service.dart';
import 'services/overdue_reminder_service.dart';
import 'services/sound_service.dart';
import 'state/agenda_controller.dart';
import 'state/finance_controller.dart';
import 'state/reminder_controller.dart';
import 'state/settings_controller.dart';
import 'web/web_entitlement_controller.dart';
import 'web/web_password_recovery_link.dart'
    show WebAuthLaunchInfo, detectWebAuthLaunch, getRawLaunchUri;
import 'web/web_launch_detector.dart' as launch_detector;

WebAuthLaunchInfo _detectLaunchInfo() {
  // Usar a URL bruta capturada no index.html (antes do clearAuthUrlParameters)
  final Uri uri = getRawLaunchUri();
  final String? pkceVerifier = launch_detector.readPkceVerifier();
  final WebAuthLaunchInfo info = detectWebAuthLaunch(uri, pkceCodeVerifier: pkceVerifier);
  return info;
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('pt_BR');

  // Detectar link de recuperação / erro ANTES de Supabase.initialize.
  // O SDK consome e limpa a URL no initialize(), então precisamos capturar
  // aqui (o código roda antes do SplashScreen montar o controller).
  final WebAuthLaunchInfo launchInfo = kIsWeb
      ? _detectLaunchInfo()
      : const WebAuthLaunchInfo();

  await Supabase.initialize(
    url: SupabaseConfig.url,
    publishableKey: SupabaseConfig.anonKey,
  );

  final UserDataStore cloudStore = UserDataStore(
    remote: SupabaseUserDataRepository(),
    currentUserId: () => Supabase.instance.client.auth.currentUser?.id,
  );
  final DataStorePort store = DataStorePort.synced(cloudStore);

  final SettingsController settingsController = SettingsController(store);
  final EntitlementService entitlementService = EntitlementService.cloud(
    store,
    settingsController,
  );
  final FinanceController financeController = FinanceController(store);
  final AgendaController agendaController = AgendaController(store);
  final ReminderController reminderController = ReminderController(store);

  void reloadAllFromStore() {
    settingsController.reloadFromStore();
    financeController.reloadFromStore();
    agendaController.reloadFromStore();
    reminderController.reloadFromStore();
  }

  final SessionBindCoordinator sessionBind = SessionBindCoordinator(
    cloudStore,
    currentUserId: () => Supabase.instance.client.auth.currentUser?.id,
    onReload: reloadAllFromStore,
    onReschedule: reminderController.rescheduleAll,
  );

  unawaited(sessionBind.bind(Supabase.instance.client.auth.currentSession?.user.id));
  Supabase.instance.client.auth.onAuthStateChange.listen((AuthState data) {
    final AuthChangeEvent event = data.event;
    if (event == AuthChangeEvent.signedOut) {
      unawaited(sessionBind.bind(null));
      return;
    }
    if (event == AuthChangeEvent.tokenRefreshed) {
      unawaited(sessionBind.onTokenRefreshed());
      return;
    }
    unawaited(sessionBind.bind(data.session?.user.id));
  });

  final NotificationService notificationService = NotificationService();
  await notificationService.init();
  reminderController.scheduler = notificationService.scheduleAll;

  final OverdueReminderService overdueReminder = OverdueReminderService(
    financeController,
    settingsController,
    notificationService,
  );
  financeController.addListener(() {
    overdueReminder.sync();
  });
  settingsController.addListener(() {
    overdueReminder.sync();
  });

  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<SettingsController>.value(
          value: settingsController,
        ),
        ChangeNotifierProvider<EntitlementService>.value(
          value: entitlementService,
        ),
        ChangeNotifierProvider<FinanceController>.value(
          value: financeController,
        ),
        ChangeNotifierProvider<AgendaController>.value(value: agendaController),
        ChangeNotifierProvider<ReminderController>.value(
          value: reminderController,
        ),
        Provider<NotificationService>.value(value: notificationService),
        Provider<OverdueReminderService>.value(value: overdueReminder),
        Provider<BackupService>(create: (_) => BackupService(store)),
        Provider<MediaService>(create: (_) => MediaService()),
        Provider<SoundService>(create: (_) => SoundService()),
        Provider<DataStorePort>.value(value: store),
        ChangeNotifierProvider<UserDataStore>.value(value: cloudStore),
        ChangeNotifierProvider<WebEntitlementController>(
          create: (_) => WebEntitlementController(
                initialPasswordRecovery: launchInfo.isPasswordRecovery,
                initialAuthError: launchInfo.authErrorMessage,
              )..refresh(),
        ),
      ],
      child: const ZoomApp(),
    ),
  );

  await overdueReminder.sync();
}
