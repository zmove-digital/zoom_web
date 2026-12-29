import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app.dart';
import 'core/config/supabase_config.dart';
import 'core/storage/open_storage.dart';
import 'core/storage/storage_service.dart';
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

  final bool useCloudSync = kIsWeb && !WebEntitlementController.isPreview;
  if (useCloudSync) {
    await Supabase.initialize(
      url: SupabaseConfig.url,
      publishableKey: SupabaseConfig.anonKey,
    );
  }

  final StorageService db = await openStorage();

  UserDataStore? cloudStore;
  if (useCloudSync) {
    cloudStore = UserDataStore(
      local: db,
      remote: SupabaseUserDataRepository(),
    );
  }

  final DataStorePort store = cloudStore != null
      ? DataStorePort.synced(cloudStore)
      : DataStorePort.local(db);

  final SettingsController settingsController = SettingsController(store);
  final EntitlementService entitlementService = EntitlementService(
    db,
    settingsController,
    enforce: !kIsWeb,
  );
  if (!kIsWeb) await entitlementService.initialize();
  final FinanceController financeController = FinanceController(store);
  final AgendaController agendaController = AgendaController(store);
  final ReminderController reminderController = ReminderController(store);

  void reloadAllFromStore() {
    settingsController.reloadFromStore();
    financeController.reloadFromStore();
    agendaController.reloadFromStore();
    reminderController.reloadFromStore();
  }

  if (cloudStore != null) {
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
      if (nextUserId == lastUserId && cloudStore!.userId == nextUserId) {
        return;
      }
      if (nextUserId == null) {
        lastUserId = null;
        await cloudStore!.signOut();
        reloadAllFromStore();
        return;
      }
      // Troca de conta: limpa estado em mem?ria antes de carregar o novo usu?rio.
      if (lastUserId != null && lastUserId != nextUserId) {
        await cloudStore!.signOut();
        reloadAllFromStore();
      }
      lastUserId = nextUserId;
      await cloudStore!.bindUser(nextUserId);
      reloadAllFromStore();
      // Agenda/lembretes dependem de recarregar scheduler ap?s bind.
      await reminderController.rescheduleAll();
    }

    // Estado inicial (sess?o j? persistida pelo Supabase).
    unawaited(bindForSession(Supabase.instance.client.auth.currentSession));
    Supabase.instance.client.auth.onAuthStateChange.listen((AuthState data) {
      unawaited(bindForSession(data.session));
      // Quando o token muda sem trocar usu?rio, um refresh silencioso ? ?til.
      if (data.event == AuthChangeEvent.tokenRefreshed) {
        scheduleReload();
      }
    });
  }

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
        Provider<BackupService>(create: (_) => BackupService(db)),
        Provider<MediaService>(create: (_) => MediaService()),
        Provider<SoundService>(create: (_) => SoundService()),
        Provider<StorageService>.value(value: db),
        Provider<DataStorePort>.value(value: store),
        ChangeNotifierProvider<UserDataStore?>.value(value: cloudStore),
        if (kIsWeb)
          ChangeNotifierProvider<WebEntitlementController>(
            create: (_) => WebEntitlementController()..refresh(),
          ),
      ],
      child: const ZoomApp(),
    ),
  );

  // Mant?m o aviso di?rio de vencidos em dia j? na abertura.
  await overdueReminder.sync();
}
