import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app.dart';
import 'core/config/supabase_config.dart';
import 'core/storage/open_storage.dart';
import 'core/storage/storage_service.dart';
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

  if (kIsWeb && !WebEntitlementController.isPreview) {
    await Supabase.initialize(
      url: SupabaseConfig.url,
      publishableKey: SupabaseConfig.anonKey,
    );
  }

  final StorageService db = await openStorage();

  final SettingsController settingsController = SettingsController(db);
  final EntitlementService entitlementService = EntitlementService(
    db,
    settingsController,
    enforce: !kIsWeb,
  );
  if (!kIsWeb) await entitlementService.initialize();
  final FinanceController financeController = FinanceController(db);
  final AgendaController agendaController = AgendaController(db);
  final ReminderController reminderController = ReminderController(db);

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
        if (kIsWeb)
          ChangeNotifierProvider<WebEntitlementController>(
            create: (_) => WebEntitlementController()..refresh(),
          ),
      ],
      child: const ZoomApp(),
    ),
  );

  // Mantém o aviso diário de vencidos em dia já na abertura.
  await overdueReminder.sync();
}
