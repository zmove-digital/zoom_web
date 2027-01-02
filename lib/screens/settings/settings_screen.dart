import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_colorpicker/flutter_colorpicker.dart'
    hide colorFromHex, colorToHex;
import 'package:provider/provider.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;

import '../../core/constants.dart';
import '../../core/utils/external_browser.dart';
import '../../core/utils/formatters.dart';
import '../../data/models/app_settings.dart';
import '../../data/models/category.dart';
import '../../services/backup_service.dart';
import '../../services/media_service.dart';
import '../../services/notification_service.dart';
import '../../services/overdue_reminder_service.dart';
import '../../services/sound_service.dart';
import '../../state/agenda_controller.dart';
import '../../state/finance_controller.dart';
import '../../state/reminder_controller.dart';
import '../../state/settings_controller.dart';
import '../../widgets/app_scaffold.dart';
import '../reminders/reminders_screen.dart';
import '../../web/web_entitlement_controller.dart';
import '../../web/web_subscription_dialog.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return AppScaffold(
      title: 'Ajustes',
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 100),
        children: const <Widget>[
          if (kIsWeb) ...<Widget>[
            _WebAccountSection(),
            SizedBox(height: 16),
          ],
          _ProfileSection(),
          SizedBox(height: 16),
          _AppearanceSection(),
          SizedBox(height: 16),
          _SoundSection(),
          if (!kIsWeb) ...<Widget>[
            SizedBox(height: 16),
            _NotificationSection(),
          ],
          SizedBox(height: 16),
          _BackupSection(),
          SizedBox(height: 16),
          _AboutSection(),
        ],
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.title, {this.icon});
  final String title;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 8, 4, 8),
      child: Row(
        children: <Widget>[
          if (icon != null) ...<Widget>[
            Icon(icon, size: 18, color: theme.colorScheme.primary),
            const SizedBox(width: 8),
          ],
          Text(
            title,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

class _WebAccountSection extends StatefulWidget {
  const _WebAccountSection();

  @override
  State<_WebAccountSection> createState() => _WebAccountSectionState();
}

class _WebAccountSectionState extends State<_WebAccountSection> {
  Timer? _pixPollTimer;
  bool _pixDialogOpen = false;
  BuildContext? _pixDialogContext;

  @override
  void dispose() {
    _pixPollTimer?.cancel();
    super.dispose();
  }

  Future<void> _showPixDialog(
    BuildContext context,
    WebEntitlementController web,
  ) async {
    if (_pixDialogOpen || web.busy) return;
    final PixPayment? pix = await web.generatePix();
    if (!mounted) return;
    if (pix == null) {
      ScaffoldMessenger.of(this.context).showSnackBar(
        SnackBar(
          content: Text(web.errorMessage ?? 'Não foi possível gerar o PIX'),
        ),
      );
      return;
    }
    _pixDialogOpen = true;
    _startPixPolling(web);
    await showDialog<void>(
      context: this.context,
      barrierDismissible: true,
      builder: (BuildContext dialogContext) {
        _pixDialogContext = dialogContext;
        return _PixPaymentDialog(
          pix: pix,
          onCopy: (String text) async {
            await Clipboard.setData(ClipboardData(text: text));
            if (mounted && this.context.mounted) {
              ScaffoldMessenger.of(this.context).showSnackBar(
                const SnackBar(content: Text('Código PIX copiado!')),
              );
            }
          },
        );
      },
    );
    _pixDialogOpen = false;
    _pixDialogContext = null;
    _pixPollTimer?.cancel();
    _pixPollTimer = null;
  }

  void _startPixPolling(WebEntitlementController web) {
    _pixPollTimer?.cancel();
    _pixPollTimer = Timer.periodic(const Duration(seconds: 10), (
      Timer timer,
    ) async {
      if (!mounted || !_pixDialogOpen) {
        timer.cancel();
        return;
      }
      final bool paid = await web.pollPayment();
      if (!mounted || !_pixDialogOpen) return;
      if (!paid) return;

      timer.cancel();
      _pixPollTimer = null;
      final BuildContext? dialogContext = _pixDialogContext;
      _pixDialogOpen = false;
      _pixDialogContext = null;
      if (dialogContext != null && dialogContext.mounted) {
        Navigator.of(dialogContext).pop();
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Pagamento confirmado! Acesso liberado.'),
          ),
        );
      }
    });
  }

  Future<void> _showPaymentOptions(WebEntitlementController web) async {
    if (_pixDialogOpen || web.busy) return;
    final String? choice = await showDialog<String>(
      context: context,
      builder: (BuildContext dialogContext) {
        final ThemeData theme = Theme.of(dialogContext);
        return AlertDialog(
          title: const Text('Assinar o ZOOM'),
          content: SizedBox(
            width: 440,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  'Escolha como prefere pagar R\$ 9,90 por mês:',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 16),
                _AccessOptionCard(
                  icon: Icons.autorenew,
                  title: 'Renovação automática mensal',
                  badge: 'Recomendado',
                  highlighted: true,
                  description:
                      'R\$ 9,90/mês descontado automaticamente no seu cartão '
                      'de crédito ou saldo do Mercado Pago. Não precisa pagar '
                      'código todo mês. Cancele quando quiser.',
                  onTap: () => Navigator.of(dialogContext).pop('subscription'),
                ),
                const SizedBox(height: 12),
                _AccessOptionCard(
                  icon: Icons.pix_outlined,
                  title: 'PIX manual (30 dias)',
                  description:
                      'Pague R\$ 9,90 uma vez via PIX e ganhe 30 dias de '
                      'acesso. Sem cobrança automática: para o mês seguinte, '
                      'basta gerar outro PIX.',
                  onTap: () => Navigator.of(dialogContext).pop('pix'),
                ),
              ],
            ),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Cancelar'),
            ),
          ],
        );
      },
    );
    if (!mounted || choice == null) return;

    if (choice == 'subscription') {
      await showDialog<bool>(
        context: context,
        barrierDismissible: true,
        builder: (_) => const AutomaticSubscriptionDialog(),
      );
      return;
    }
    if (choice == 'pix' && mounted) {
      await _showPixDialog(context, web);
    }
  }

  Future<void> _showActiveAccessDialog(WebEntitlementController web) async {
    final WebEntitlement? ent = web.entitlement;
    String? expiresLabel;
    final String? iso = ent?.subscriptionExpiresAt;
    if (iso != null) {
      final DateTime? dt = DateTime.tryParse(iso)?.toLocal();
      if (dt != null) {
        final String d = dt.day.toString().padLeft(2, '0');
        final String m = dt.month.toString().padLeft(2, '0');
        expiresLabel = '$d/$m/${dt.year}';
      }
    }

    await showDialog<void>(
      context: context,
      builder: (BuildContext dialogContext) {
        return AlertDialog(
          title: const Text('Seu acesso está ativo'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                ent?.hasMpSubscription == true
                    ? 'Assinatura com renovação automática mensal no Mercado Pago (R\$ 9,90/mês).'
                    : 'Acesso mensal liberado por pagamento (R\$ 9,90).',
              ),
              if (expiresLabel != null) ...<Widget>[
                const SizedBox(height: 8),
                Text('Válido até: $expiresLabel'),
              ],
              if (ent?.hasMpSubscription == true) ...<Widget>[
                const SizedBox(height: 12),
                Text(
                  'Para consultar ou cancelar a renovação automática, acesse '
                  'suas assinaturas no Mercado Pago.',
                  style: Theme.of(dialogContext).textTheme.bodySmall,
                ),
              ],
            ],
          ),
          actions: <Widget>[
            if (ent?.hasMpSubscription == true)
              TextButton.icon(
                onPressed: () => openExternalUrl(
                  'https://www.mercadopago.com.br/subscriptions',
                ),
                icon: const Icon(Icons.open_in_new, size: 18),
                label: const Text('Mercado Pago'),
              ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Fechar'),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final WebEntitlementController web =
        context.watch<WebEntitlementController>();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        const _SectionTitle(
          'Conta e assinatura',
          icon: Icons.account_circle_outlined,
        ),
        Card(
          child: Column(
            children: <Widget>[
              ListTile(
                leading: const Icon(Icons.mail_outline),
                title: const Text('Conta'),
                subtitle: Text(
                  web.inPreview
                      ? 'Modo prévia (sem login)'
                      : (web.user?.email ?? 'Não conectada'),
                ),
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.workspace_premium_outlined),
                title: const Text('Acesso'),
                subtitle: Text(
                  web.inPreview
                      ? 'Prévia do layout'
                      : switch (web.state) {
                          WebAccessState.trial =>
                            'Teste grátis • ${web.entitlement?.daysRemaining ?? 7} dias restantes',
                          WebAccessState.active => 'Assinatura mensal ativa',
                          _ => 'Verificando...',
                        },
                ),
                trailing: switch (web.state) {
                  WebAccessState.trial when !web.busy => const Icon(
                    Icons.payments_outlined,
                    color: Colors.green,
                  ),
                  WebAccessState.active => const Icon(Icons.chevron_right),
                  _ => null,
                },
                onTap: switch (web.state) {
                  WebAccessState.trial when !web.busy =>
                    () => _showPaymentOptions(web),
                  WebAccessState.active =>
                    () => _showActiveAccessDialog(web),
                  _ => null,
                },
              ),
              if (!web.inPreview) ...<Widget>[
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.logout),
                  title: const Text('Sair da conta'),
                  onTap: () => web.signOut(),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _ProfileSection extends StatelessWidget {
  const _ProfileSection();

  @override
  Widget build(BuildContext context) {
    final SettingsController settings = context.watch<SettingsController>();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        const _SectionTitle('Perfil', icon: Icons.person_outline),
        Card(
          child: Column(
            children: <Widget>[
              ListTile(
                leading: const Icon(Icons.badge_outlined),
                title: const Text('Seu nome'),
                subtitle: Text(
                  settings.settings.userName.isEmpty
                      ? 'Não definido'
                      : settings.settings.userName,
                ),
                onTap: () async {
                  final TextEditingController c = TextEditingController(
                    text: settings.settings.userName,
                  );
                  final String? value = await _textDialog(
                    context,
                    'Seu nome',
                    c,
                  );
                  if (value != null) await settings.setUserName(value);
                },
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.attach_money),
                title: const Text('Moeda'),
                subtitle: Text(settings.settings.currencyCode),
                trailing: const Icon(Icons.chevron_right),
                onTap: () async {
                  final String? code = await showDialog<String>(
                    context: context,
                    builder:
                        (BuildContext context) => SimpleDialog(
                          title: const Text('Escolha a moeda'),
                          children:
                              kCurrencyOptions
                                  .map(
                                    (String c) => SimpleDialogOption(
                                      onPressed:
                                          () => Navigator.pop(context, c),
                                      child: Text(
                                        '$c (${kCurrencySymbols[c]})',
                                      ),
                                    ),
                                  )
                                  .toList(),
                        ),
                  );
                  if (code != null) await settings.setCurrency(code);
                },
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _AppearanceSection extends StatelessWidget {
  const _AppearanceSection();

  @override
  Widget build(BuildContext context) {
    final SettingsController settings = context.watch<SettingsController>();
    final MediaService media = context.read<MediaService>();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        const _SectionTitle('Aparência', icon: Icons.palette_outlined),
        Card(
          child: Column(
            children: <Widget>[
              ListTile(
                leading: const Icon(Icons.brightness_6_outlined),
                title: const Text('Tema'),
                subtitle: Text(_themeLabel(settings.settings.themeMode)),
                trailing: const Icon(Icons.chevron_right),
                onTap: () async {
                  final AppThemeMode? mode =
                      await showModalBottomSheet<AppThemeMode>(
                        context: context,
                        builder:
                            (BuildContext context) => SafeArea(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children:
                                    AppThemeMode.values
                                        .map(
                                          (AppThemeMode m) => ListTile(
                                            title: Text(_themeLabel(m)),
                                            onTap:
                                                () => Navigator.pop(context, m),
                                          ),
                                        )
                                        .toList(),
                              ),
                            ),
                      );
                  if (mode != null) await settings.setThemeMode(mode);
                },
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.color_lens_outlined),
                title: const Text('Cor principal'),
                trailing: Container(
                  width: 28,
                  height: 28,
                  decoration: BoxDecoration(
                    color: colorFromHex(settings.settings.seedColorHex),
                    shape: BoxShape.circle,
                  ),
                ),
                onTap:
                    () => _pickColor(
                      context,
                      colorFromHex(settings.settings.seedColorHex),
                      (String v) => settings.setSeedColor(v),
                    ),
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.gradient_outlined),
                title: const Text('Cor de destaque'),
                trailing: Container(
                  width: 28,
                  height: 28,
                  decoration: BoxDecoration(
                    color: colorFromHex(settings.settings.accentColorHex),
                    shape: BoxShape.circle,
                  ),
                ),
                onTap:
                    () => _pickColor(
                      context,
                      colorFromHex(settings.settings.accentColorHex),
                      (String v) => settings.setAccentColor(v),
                    ),
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.person_outlined),
                title: const Text('Foto de perfil'),
                subtitle: Text(
                  settings.settings.profileImagePath == null
                      ? 'Sem foto'
                      : settings.settings.profileImagePath!.isEmpty
                      ? 'Sem foto'
                      : 'Foto definida',
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    if (settings.settings.profileImagePath != null &&
                        settings.settings.profileImagePath!.isNotEmpty)
                      IconButton(
                        icon: const Icon(Icons.delete_outline),
                        onPressed: () async {
                          await settings.setProfileImage(null);
                        },
                      ),
                    const Icon(Icons.chevron_right),
                  ],
                ),
                onTap: () async {
                  final String? path = await media.pickImage();
                  if (path != null) await settings.setProfileImage(path);
                },
              ),
              const Divider(height: 1),
              _sliderTile(
                context,
                'Opacidade dos cards',
                settings.settings.cardOpacity,
                0.5,
                1.0,
                (double v) => settings.setCardOpacity(v),
              ),
              const Divider(height: 1),
              _sliderTile(
                context,
                'Tamanho da fonte',
                settings.settings.fontScale,
                0.9,
                1.4,
                (double v) => settings.setFontScale(v),
              ),
              const Divider(height: 1),
              SwitchListTile(
                secondary: const Icon(Icons.rounded_corner),
                title: const Text('Cards arredondados'),
                value: settings.settings.useRoundedCards,
                onChanged: (bool v) async { await settings.setRoundedCards(v); },
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.restart_alt),
                title: const Text('Voltar à configuração original'),
                subtitle: const Text(
                  'Tema, cores e fonte — seus dados ficam intactos',
                ),
                onTap: () async {
                  final bool? confirm = await showDialog<bool>(
                    context: context,
                    builder:
                        (BuildContext context) => AlertDialog(
                          title: const Text('Voltar à configuração original?'),
                          content: const Text(
                            'Restaura tema, cores, imagem de fundo, opacidade, '
                            'tamanho da fonte e forma dos cards. Lançamentos, '
                            'contas, metas, categorias e seus dados pessoais '
                            'não serão alterados.',
                          ),
                          actions: <Widget>[
                            TextButton(
                              onPressed: () => Navigator.pop(context, false),
                              child: const Text('Cancelar'),
                            ),
                            FilledButton(
                              onPressed: () => Navigator.pop(context, true),
                              child: const Text('Restaurar'),
                            ),
                          ],
                        ),
                  );
                  if (confirm != true || !context.mounted) return;
                  await settings.resetAppearance();
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Configuração original restaurada.'),
                    ),
                  );
                },
              ),
            ],
          ),
        ),
      ],
    );
  }

  static String _themeLabel(AppThemeMode mode) {
    switch (mode) {
      case AppThemeMode.system:
        return 'Seguir o sistema';
      case AppThemeMode.light:
        return 'Claro';
      case AppThemeMode.dark:
        return 'Escuro';
    }
  }
}

class _SoundSection extends StatelessWidget {
  const _SoundSection();

  @override
  Widget build(BuildContext context) {
    final SettingsController settings = context.watch<SettingsController>();
    final SoundService sound = context.read<SoundService>();
    final MediaService media = context.read<MediaService>();
    final String? tap = settings.settings.tapSoundPath;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        const _SectionTitle(
          kIsWeb ? 'Sons' : 'Sons e vibração',
          icon: Icons.volume_up_outlined,
        ),
        Card(
          child: Column(
            children: <Widget>[
              SwitchListTile(
                secondary: const Icon(Icons.music_note_outlined),
                title: const Text('Sons do app'),
                value: settings.settings.soundEnabled,
                onChanged: (bool v) async { await settings.setSoundEnabled(v); },
              ),
              if (!kIsWeb) ...<Widget>[
                const Divider(height: 1),
                SwitchListTile(
                  secondary: const Icon(Icons.vibration),
                  title: const Text('Vibrar ao tocar'),
                  value: settings.settings.hapticsEnabled,
                  onChanged: (bool v) async { await settings.setHaptics(v); },
                ),
              ],
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.touch_app_outlined),
                title: const Text('Som de toque'),
                subtitle: Text(
                  tap == null
                      ? 'Padrão do sistema'
                      : tap.split(RegExp(r'[\\/]')).last,
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    IconButton(
                      icon: const Icon(Icons.play_arrow),
                      onPressed:
                          () => sound.playTap(
                            path: tap,
                            enabled: true,
                            haptics: false,
                          ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.folder_open),
                      onPressed: () async {
                        final String? path = await media.pickSound();
                        if (path != null) await settings.setTapSound(path);
                      },
                    ),
                    if (tap != null)
                      IconButton(
                        icon: const Icon(Icons.clear),
                        onPressed: () async { await settings.setTapSound(null); },
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _NotificationSection extends StatelessWidget {
  const _NotificationSection();

  @override
  Widget build(BuildContext context) {
    final SettingsController settings = context.watch<SettingsController>();
    final NotificationService notifications =
        context.read<NotificationService>();
    final OverdueReminderService overdue =
        context.read<OverdueReminderService>();
    final MediaService media = context.read<MediaService>();
    final String? sound = settings.settings.notificationSoundPath;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        const _SectionTitle('Notificações', icon: Icons.notifications_outlined),
        Card(
          child: Column(
            children: <Widget>[
              SwitchListTile(
                secondary: const Icon(Icons.notifications_active_outlined),
                title: const Text('Ativar notificações'),
                subtitle: const Text('Lembretes, alarmes e avisos'),
                value: settings.settings.notificationsEnabled,
                onChanged: (bool v) async {
                  await settings.setNotificationsEnabled(v);
                  if (v) await notifications.requestPermissions();
                },
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.music_note),
                title: const Text('Som de notificação'),
                subtitle: Text(
                  sound == null
                      ? 'Padrão do sistema'
                      : sound.split(RegExp(r'[\\/]')).last,
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    IconButton(
                      icon: const Icon(Icons.play_arrow),
                      onPressed:
                          () =>
                              sound == null
                                  ? null
                                  : context.read<SoundService>().playFile(
                                    sound,
                                  ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.folder_open),
                      onPressed: () async {
                        final String? path = await media.pickSound();
                        if (path != null) await settings.setNotificationSound(path);
                      },
                    ),
                    if (sound != null)
                      IconButton(
                        icon: const Icon(Icons.clear),
                        onPressed: () async { await settings.setNotificationSound(null); },
                      ),
                  ],
                ),
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.alarm),
                title: const Text('Gerenciar lembretes'),
                trailing: const Icon(Icons.chevron_right),
                onTap:
                    () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const RemindersScreen(),
                      ),
                    ),
              ),
              const Divider(height: 1),
              SwitchListTile(
                secondary: const Icon(Icons.error_outline),
                title: const Text('Avisar lançamentos vencidos'),
                subtitle: Text(
                  settings.settings.overdueReminderEnabled
                      ? 'Todo dia às ${settings.settings.overdueReminderHour.toString().padLeft(2, '0')}:${settings.settings.overdueReminderMinute.toString().padLeft(2, '0')}'
                      : 'Desativado',
                ),
                value: settings.settings.overdueReminderEnabled,
                onChanged: (bool v) async {
                  await settings.setOverdueReminder(enabled: v);
                  if (v) await notifications.requestPermissions();
                  await overdue.sync();
                },
              ),
              if (settings.settings.overdueReminderEnabled) ...<Widget>[
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.schedule),
                  title: const Text('Horário do aviso de vencidos'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () async {
                    final TimeOfDay? t = await showTimePicker(
                      context: context,
                      initialTime: TimeOfDay(
                        hour: settings.settings.overdueReminderHour,
                        minute: settings.settings.overdueReminderMinute,
                      ),
                    );
                    if (t != null) {
                      await settings.setOverdueReminder(
                        hour: t.hour,
                        minute: t.minute,
                      );
                      await overdue.sync();
                    }
                  },
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _BackupSection extends StatelessWidget {
  const _BackupSection();

  @override
  Widget build(BuildContext context) {
    final SettingsController settings = context.watch<SettingsController>();
    final BackupService backup = context.read<BackupService>();
    final NotificationService notifications =
        context.read<NotificationService>();
    final FinanceController finance = context.read<FinanceController>();
    final AgendaController agenda = context.read<AgendaController>();
    final ReminderController reminders = context.read<ReminderController>();
    final DateTime? last = settings.settings.lastBackupAt;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        const _SectionTitle('Backup dos dados', icon: Icons.backup_outlined),
        Card(
          child: Column(
            children: <Widget>[
              if (!kIsWeb) ...<Widget>[
                ListTile(
                  leading: const Icon(Icons.mail_outline),
                  title: const Text('E-mail para backup'),
                  subtitle: Text(
                    settings.settings.backupEmail.isEmpty
                        ? 'Não definido'
                        : settings.settings.backupEmail,
                  ),
                  onTap: () async {
                    final TextEditingController c = TextEditingController(
                      text: settings.settings.backupEmail,
                    );
                    final String? value = await _textDialog(
                      context,
                      'E-mail para backup',
                      c,
                      keyboard: TextInputType.emailAddress,
                    );
                    if (value != null) await settings.setBackupEmail(value);
                  },
                ),
                const Divider(height: 1),
              ],
              ListTile(
                leading: const Icon(Icons.upload_file_outlined),
                title: const Text('Executar Backup'),
                isThreeLine: true,
                subtitle: Text(
                  <String>[
                    kIsWeb
                        ? 'Arquivo JSON salvo neste navegador'
                        : 'E-mail, WhatsApp ou Google Drive',
                    last == null
                        ? 'Nunca enviado'
                        : 'Último: ${DateHelpers.dateTime.format(last)}',
                  ].join(' • '),
                ),
                onTap: () async {
                  String? destination;
                  if (kIsWeb) {
                    destination = 'Download';
                  } else {
                    destination = await _pickBackupDestination(context);
                    if (destination == null) return;
                  }
                  await backup.shareBackup(
                    email:
                        destination == 'E-mail'
                            ? settings.settings.backupEmail
                            : null,
                    destination: destination,
                  );
                  await settings.markBackupDone();
                },
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.restore_outlined),
                title: const Text('Restaurar um Backup'),
                subtitle: const Text('Substitui os dados atuais'),
                onTap:
                    () => _restore(
                      context,
                      backup,
                      settings,
                      finance,
                      agenda,
                      reminders,
                    ),
              ),
              if (!kIsWeb) ...<Widget>[
                const Divider(height: 1),
                SwitchListTile(
                  secondary: const Icon(Icons.schedule_send_outlined),
                  title: const Text('Lembrar de fazer backup'),
                  subtitle: Text(
                    'Todo dia às ${settings.settings.backupReminderHour.toString().padLeft(2, '0')}:${settings.settings.backupReminderMinute.toString().padLeft(2, '0')}',
                  ),
                  value: settings.settings.backupReminderEnabled,
                  onChanged: (bool v) async {
                    await settings.setBackupReminder(enabled: v);
                    if (v) {
                      await notifications.scheduleBackupReminder(
                        settings.settings.backupReminderHour,
                        settings.settings.backupReminderMinute,
                      );
                    } else {
                      await notifications.cancelBackupReminder();
                    }
                  },
                ),
                if (settings.settings.backupReminderEnabled) ...<Widget>[
                  const Divider(height: 1),
                  ListTile(
                    leading: const Icon(Icons.access_time),
                    title: const Text('Horário do lembrete'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () async {
                      final TimeOfDay? t = await showTimePicker(
                        context: context,
                        initialTime: TimeOfDay(
                          hour: settings.settings.backupReminderHour,
                          minute: settings.settings.backupReminderMinute,
                        ),
                      );
                      if (t != null) {
                        await settings.setBackupReminder(
                          hour: t.hour,
                          minute: t.minute,
                        );
                        await notifications.scheduleBackupReminder(
                          t.hour,
                          t.minute,
                        );
                      }
                    },
                  ),
                ],
              ],
            ],
          ),
        ),
      ],
    );
  }

  Future<String?> _pickBackupDestination(BuildContext context) {
    return showModalBottomSheet<String>(
      context: context,
      builder:
          (BuildContext ctx) => SafeArea(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                const Padding(
                  padding: EdgeInsets.fromLTRB(16, 16, 16, 8),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      'Enviar backup por',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                ),
                ListTile(
                  leading: const Icon(Icons.mail_outline),
                  title: const Text('E-mail'),
                  onTap: () => Navigator.pop(ctx, 'E-mail'),
                ),
                ListTile(
                  leading: const Icon(Icons.chat_outlined),
                  title: const Text('WhatsApp'),
                  onTap: () => Navigator.pop(ctx, 'WhatsApp'),
                ),
                ListTile(
                  leading: const Icon(Icons.cloud_outlined),
                  title: const Text('Google Drive'),
                  onTap: () => Navigator.pop(ctx, 'Google Drive'),
                ),
                const SizedBox(height: 8),
              ],
            ),
          ),
    );
  }

  Future<void> _restore(
    BuildContext context,
    BackupService backup,
    SettingsController settings,
    FinanceController finance,
    AgendaController agenda,
    ReminderController reminders,
  ) async {
    final bool? ok = await showDialog<bool>(
      context: context,
      builder:
          (BuildContext context) => AlertDialog(
            title: const Text('Restaurar backup?'),
            content: const Text(
              'Os dados atuais serão substituídos pelos dados do arquivo escolhido.',
            ),
            actions: <Widget>[
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Cancelar'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Continuar'),
              ),
            ],
          ),
    );
    if (ok != true) return;
    final String? raw = await backup.pickBackupRaw();
    if (!context.mounted) return;
    if (raw == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Nenhum arquivo selecionado')),
      );
      return;
    }
    RestoreOutcome outcome = await backup.restoreFromRaw(raw);
    if (!context.mounted) return;
    if (outcome == RestoreOutcome.ok) {
      settings.reload();
      finance.reload();
      agenda.reload();
      reminders.reload();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Backup restaurado com sucesso!')),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Não foi possível restaurar o arquivo')),
      );
    }
  }
}

class _AboutSection extends StatelessWidget {
  const _AboutSection();

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        const _SectionTitle('Sobre', icon: Icons.info_outline),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  '${AppInfo.appName} • v${AppInfo.version}',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Gerenciador Financeiro',
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Dialog que mostra o PIX gerado (QR Code + copia e cola).
class _AccessOptionCard extends StatelessWidget {
  const _AccessOptionCard({
    required this.icon,
    required this.title,
    required this.description,
    required this.onTap,
    this.badge,
    this.highlighted = false,
  });

  final IconData icon;
  final String title;
  final String description;
  final VoidCallback onTap;
  final String? badge;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Material(
      color: highlighted
          ? theme.colorScheme.primary.withValues(alpha: 0.08)
          : theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.4),
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: highlighted
                  ? theme.colorScheme.primary
                  : theme.colorScheme.outlineVariant,
            ),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Icon(icon, color: theme.colorScheme.primary, size: 28),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Wrap(
                      spacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: <Widget>[
                        Text(
                          title,
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (badge != null)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: theme.colorScheme.primary,
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Text(
                              badge!,
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: theme.colorScheme.onPrimary,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      description,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PixPaymentDialog extends StatelessWidget {
  const _PixPaymentDialog({
    required this.pix,
    required this.onCopy,
  });

  final PixPayment pix;
  final Future<void> Function(String) onCopy;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return AlertDialog(
      title: const Text('Pagar com PIX (30 dias)'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              'R\$ 9,90 por 30 dias',
              style: theme.textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w800,
                color: theme.colorScheme.primary,
              ),
            ),
            const SizedBox(height: 16),
            if (pix.qrCodeBase64.isNotEmpty) ...<Widget>[
              Center(
                child: Image.memory(
                  base64Decode(pix.qrCodeBase64),
                  width: 200,
                  height: 200,
                  fit: BoxFit.contain,
                ),
              ),
              const SizedBox(height: 16),
            ],
            Text(
              'Copia e cola:',
              style: theme.textTheme.labelLarge,
            ),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(8),
              ),
              child: SelectableText(
                pix.copiaECola,
                style: theme.textTheme.bodySmall?.copyWith(
                  fontFamily: 'monospace',
                ),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: <Widget>[
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => onCopy(pix.copiaECola),
                    icon: const Icon(Icons.copy_outlined, size: 18),
                    label: const Text('Copiar código'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'Abra o app do seu banco, escolha "Pagar com PIX" > "Copia e cola" e cole o código acima.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Válido por 30 dias após a confirmação, sem débito automático. Para o mês seguinte, basta gerar um novo PIX.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'O app verifica automaticamente a cada 10s. O diálogo fechará quando o pagamento for confirmado.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Fechar'),
        ),
      ],
    );
  }
}

/// Funções auxiliares de nível superior (top-level).
Future<String?> _textDialog(
  BuildContext context,
  String title,
  TextEditingController controller, {
  TextInputType keyboard = TextInputType.text,
  int? maxLength,
}) {
  return showDialog<String>(
    context: context,
    builder:
        (BuildContext context) => AlertDialog(
          title: Text(title),
          content: TextField(
            controller: controller,
            autofocus: true,
            keyboardType: keyboard,
            maxLength: maxLength,
            decoration: const InputDecoration(labelText: 'Valor'),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, controller.text.trim()),
              child: const Text('Salvar'),
            ),
          ],
        ),
  );
}

Future<void> _pickColor(
  BuildContext context,
  Color initial,
  ValueChanged<String> onPicked,
) async {
  Color current = initial;
  final Color? result = await showDialog<Color>(
    context: context,
    builder:
        (BuildContext context) => AlertDialog(
          title: const Text('Escolha uma cor'),
          content: SingleChildScrollView(
            child: ColorPicker(
              pickerColor: current,
              onColorChanged: (Color c) => current = c,
              enableAlpha: false,
              labelTypes: const <ColorLabelType>[],
              pickerAreaHeightPercent: 0.7,
            ),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, current),
              child: const Text('Escolher'),
            ),
          ],
        ),
  );
  if (result != null) {
    onPicked(colorToHex(result));
  }
}

Widget _sliderTile(
  BuildContext context,
  String label,
  double value,
  double min,
  double max,
  ValueChanged<double> onChanged,
) {
  return Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: <Widget>[
            Text(label),
            Text('${(value * 100).toStringAsFixed(0)}%'),
          ],
        ),
        Slider(
          value: value.clamp(min, max).toDouble(),
          min: min,
          max: max,
          onChanged: onChanged,
        ),
      ],
    ),
  );
}