import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app.dart';
import 'core/config/supabase_config.dart';
import 'data/remote/supabase_user_data_repository.dart';
import 'data/sync/data_store_port.dart';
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

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('pt_BR');

  await Supabase.initialize(
    url: SupabaseConfig.url,
    publishableKey: SupabaseConfig.anonKey,
  );

  final UserDataStore cloudStore = UserDataStore(
    remote: SupabaseUserDataRepository(),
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

  String? lastUserId;
  bool reloadScheduled = false;
  void scheduleReload() {
    if (reloadScheduled) return;
    reloadScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      reloadScheduled = false;
      reloadAllFromStore();
    });
  }

  Future<void> bindForSession(Session? session) async {
    final String? nextUserId = session?.user.id;
    if (nextUserId == lastUserId && cloudStore.userId == nextUserId) {
      return;
    }
    if (nextUserId == null) {
      lastUserId = null;
      await cloudStore.signOut();
      reloadAllFromStore();
      return;
    }
    // Troca de conta: limpa estado em mem?ria antes de carregar o novo usu?rio.
    if (lastUserId != null && lastUserId != nextUserId) {
      await cloudStore.signOut();
      reloadAllFromStore();
    }
    lastUserId = nextUserId;
    await cloudStore.bindUser(nextUserId);
    reloadAllFromStore();
    await reminderController.rescheduleAll();
  }

  unawaited(bindForSession(Supabase.instance.client.auth.currentSession));
  Supabase.instance.client.auth.onAuthStateChange.listen((AuthState data) {
    unawaited(bindForSession(data.session));
    if (data.event == AuthChangeEvent.tokenRefreshed) {
      scheduleReload();
    }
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
          create: (_) => WebEntitlementController()..refresh(),
        ),
      ],
      child: const ZoomApp(),
    ),
  );

  await overdueReminder.sync();
}
