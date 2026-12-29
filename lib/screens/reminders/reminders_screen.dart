import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/utils/formatters.dart';
import '../../core/utils/id_generator.dart';
import '../../data/models/reminder.dart';
import '../../services/media_service.dart';
import '../../services/notification_service.dart';
import '../../services/sound_service.dart';
import '../../state/reminder_controller.dart';
import '../../state/settings_controller.dart';
import '../../web/desktop/desktop_theme.dart';
import '../../widgets/app_scaffold.dart';
import '../../widgets/empty_state.dart';

String _repeatLabel(ReminderRepeat r) {
  switch (r) {
    case ReminderRepeat.none:
      return 'Uma vez';
    case ReminderRepeat.daily:
      return 'Todo dia';
    case ReminderRepeat.weekly:
      return 'Toda semana';
    case ReminderRepeat.monthly:
      return 'Todo mês';
  }
}

class RemindersScreen extends StatelessWidget {
  const RemindersScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final ReminderController controller = context.watch<ReminderController>();
    final List<Reminder> items = controller.upcoming;
    final bool isDesktop = DesktopPalette.isDesktopShell(context);

    Widget body;
    if (items.isEmpty) {
      body = EmptyState(
        icon: Icons.alarm_outlined,
        title: 'Nenhum lembrete',
        message:
            'Crie alarmes para pagar contas, registrar gastos ou escrever no diário.',
        action: FilledButton.icon(
          onPressed: () => _openEditor(context, null),
          icon: const Icon(Icons.add),
          label: const Text('Criar lembrete'),
        ),
      );
    } else if (isDesktop) {
      body = LayoutBuilder(
        builder: (BuildContext context, BoxConstraints constraints) {
          final double w = constraints.maxWidth;
          final int columns = w >= 1100
              ? 3
              : w >= 700
                  ? 2
                  : 1;
          return GridView.builder(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 100),
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: columns,
              crossAxisSpacing: 14,
              mainAxisSpacing: 14,
              mainAxisExtent: 168,
            ),
            itemCount: items.length,
            itemBuilder: (BuildContext context, int index) {
              final Reminder r = items[index];
              return _ReminderCard(
                reminder: r,
                onTap: () => _openEditor(context, r),
                onToggle: (bool v) => controller.toggle(r, v),
              );
            },
          );
        },
      );
    } else {
      body = ListView.separated(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 100),
        itemCount: items.length,
        separatorBuilder: (_, __) => const SizedBox(height: 12),
        itemBuilder: (BuildContext context, int index) {
          final Reminder r = items[index];
          return _ReminderCard(
            reminder: r,
            onTap: () => _openEditor(context, r),
            onToggle: (bool v) => controller.toggle(r, v),
          );
        },
      );
    }

    return AppScaffold(
      title: 'Lembretes e alarmes',
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openEditor(context, null),
        icon: const Icon(Icons.add),
        label: const Text('Novo'),
        backgroundColor: isDesktop ? DesktopPalette.purple : null,
        foregroundColor: isDesktop ? Colors.white : null,
      ),
      body: body,
    );
  }

  void _openEditor(BuildContext context, Reminder? reminder) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (_) => _ReminderEditor(reminder: reminder),
    );
  }
}

class _ReminderCard extends StatelessWidget {
  const _ReminderCard({
    required this.reminder,
    required this.onTap,
    required this.onToggle,
  });

  final Reminder reminder;
  final VoidCallback onTap;
  final ValueChanged<bool> onToggle;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final bool isDesktop = DesktopPalette.isDesktopShell(context);
    final DesktopPaletteData p = DesktopPalette.of(context);
    final Color accent =
        reminder.enabled ? DesktopPalette.purple : p.muted;
    final Color bg = isDesktop ? p.card : theme.colorScheme.surface;
    final Color border = isDesktop
        ? (reminder.enabled
            ? DesktopPalette.purple.withValues(alpha: 0.35)
            : p.border)
        : theme.colorScheme.outline.withValues(alpha: 0.18);
    final Color titleColor = isDesktop ? p.text : theme.colorScheme.onSurface;
    final Color subColor = isDesktop ? p.muted : theme.colorScheme.onSurfaceVariant;
    final String title = reminder.title.isEmpty ? 'Lembrete' : reminder.title;
    final String when =
        '${DateHelpers.dateTime.format(reminder.dateTime)} • ${_repeatLabel(reminder.repeat)}';

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Ink(
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: border),
            boxShadow: isDesktop
                ? <BoxShadow>[
                    BoxShadow(
                      color: accent.withValues(alpha: reminder.enabled ? 0.10 : 0.03),
                      blurRadius: 24,
                      offset: const Offset(0, 10),
                    ),
                  ]
                : null,
          ),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Container(
                      width: 46,
                      height: 46,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(14),
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: <Color>[
                            accent.withValues(alpha: reminder.enabled ? 0.95 : 0.35),
                            (reminder.enabled ? DesktopPalette.blue : p.border)
                                .withValues(alpha: reminder.enabled ? 0.55 : 0.25),
                          ],
                        ),
                        boxShadow: reminder.enabled && isDesktop
                            ? <BoxShadow>[
                                BoxShadow(
                                  color: DesktopPalette.purple.withValues(alpha: 0.35),
                                  blurRadius: 14,
                                  offset: const Offset(0, 6),
                                ),
                              ]
                            : null,
                      ),
                      child: Icon(
                        reminder.enabled ? Icons.alarm_rounded : Icons.alarm_off_rounded,
                        color: Colors.white,
                        size: 22,
                      ),
                    ),
                    const Spacer(),
                    Switch.adaptive(
                      value: reminder.enabled,
                      onChanged: onToggle,
                      activeThumbColor: isDesktop ? DesktopPalette.turquoise : null,
                      activeTrackColor:
                          isDesktop ? DesktopPalette.turquoise.withValues(alpha: 0.35) : null,
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: titleColor,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (reminder.message.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 4),
                  Text(
                    reminder.message,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: subColor,
                      height: 1.4,
                    ),
                  ),
                ],
                const Spacer(),
                Row(
                  children: <Widget>[
                    Icon(
                      Icons.schedule_rounded,
                      size: 14,
                      color: isDesktop ? DesktopPalette.blue : subColor,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        when,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: subColor,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                    if (reminder.enabled)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(
                          color: DesktopPalette.green.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: DesktopPalette.green.withValues(alpha: 0.35),
                          ),
                        ),
                        child: Text(
                          'Ativo',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: DesktopPalette.green,
                            fontWeight: FontWeight.w700,
                            fontSize: 10,
                          ),
                        ),
                      )
                    else
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(
                          color: p.muted.withValues(alpha: 0.10),
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: p.muted.withValues(alpha: 0.25),
                          ),
                        ),
                        child: Text(
                          'Pausado',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: p.muted,
                            fontWeight: FontWeight.w700,
                            fontSize: 10,
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ReminderEditor extends StatefulWidget {
  const _ReminderEditor({this.reminder});

  final Reminder? reminder;

  @override
  State<_ReminderEditor> createState() => _ReminderEditorState();
}

class _ReminderEditorState extends State<_ReminderEditor> {
  late TextEditingController _title;
  late TextEditingController _message;
  late DateTime _dateTime;
  late ReminderRepeat _repeat;
  String? _soundPath;

  @override
  void initState() {
    super.initState();
    final Reminder? r = widget.reminder;
    _title = TextEditingController(text: r?.title ?? '');
    _message = TextEditingController(text: r?.message ?? '');
    _dateTime = r?.dateTime ?? DateTime.now().add(const Duration(hours: 1));
    _repeat = r?.repeat ?? ReminderRepeat.none;
    _soundPath = r?.soundPath;
  }

  @override
  void dispose() {
    _title.dispose();
    _message.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final DateTime? date = await showDatePicker(
      context: context,
      initialDate: _dateTime,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (date == null || !mounted) return;
    setState(() {
      _dateTime = DateTime(
        date.year,
        date.month,
        date.day,
        _dateTime.hour,
        _dateTime.minute,
      );
    });
  }

  Future<void> _pickTime() async {
    final TimeOfDay? time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_dateTime),
    );
    if (time == null || !mounted) return;
    setState(() {
      _dateTime = DateTime(
        _dateTime.year,
        _dateTime.month,
        _dateTime.day,
        time.hour,
        time.minute,
      );
    });
  }

  Future<void> _pickSound() async {
    final MediaService media = context.read<MediaService>();
    final String? path = await media.pickSound();
    if (path != null) setState(() => _soundPath = path);
  }

  Future<void> _save() async {
    final ReminderController controller = context.read<ReminderController>();
    final NotificationService notifications =
        context.read<NotificationService>();
    final SettingsController settings = context.read<SettingsController>();

    final String title = _title.text.trim();
    if (title.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Dê um título ao lembrete')),
      );
      return;
    }

    final Reminder reminder = Reminder(
      id: widget.reminder?.id ?? newId(),
      title: title,
      message: _message.text.trim(),
      dateTime: _dateTime,
      repeat: _repeat,
      soundPath: _soundPath,
      enabled: widget.reminder?.enabled ?? true,
    );

    if (widget.reminder == null) {
      await controller.add(reminder);
    } else {
      await controller.update(reminder);
    }

    if (settings.settings.notificationsEnabled) {
      await notifications.requestPermissions();
    }

    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _testSound() async {
    final SoundService sound = context.read<SoundService>();
    final SettingsController settings = context.read<SettingsController>();
    if (_soundPath != null) {
      await sound.playFile(_soundPath!);
    } else {
      await sound.playTap(
        path: settings.settings.notificationSoundPath,
        enabled: true,
        haptics: false,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Padding(
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        top: 16,
        bottom: MediaQuery.of(context).viewInsets.bottom + 20,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: theme.colorScheme.outline.withValues(alpha: 0.4),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 18),
            Text(
              widget.reminder == null ? 'Novo lembrete' : 'Editar lembrete',
              style: theme.textTheme.titleLarge
                  ?.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _title,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(labelText: 'Título'),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _message,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(labelText: 'Mensagem'),
            ),
            const SizedBox(height: 14),
            Row(
              children: <Widget>[
                Expanded(
                  child: ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 10),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                      side: BorderSide(
                          color:
                              theme.colorScheme.outline.withValues(alpha: 0.3)),
                    ),
                    leading: const Icon(Icons.calendar_today_outlined),
                    title: const Text('Data'),
                    subtitle: Text(DateHelpers.full.format(_dateTime)),
                    onTap: _pickDate,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 10),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                      side: BorderSide(
                          color:
                              theme.colorScheme.outline.withValues(alpha: 0.3)),
                    ),
                    leading: const Icon(Icons.schedule),
                    title: const Text('Horário'),
                    subtitle: Text(DateHelpers.time.format(_dateTime)),
                    onTap: _pickTime,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            DropdownButtonFormField<ReminderRepeat>(
              initialValue: _repeat,
              decoration: const InputDecoration(
                labelText: 'Repetição',
                prefixIcon: Icon(Icons.repeat),
              ),
              items: ReminderRepeat.values
                  .map(
                    (ReminderRepeat r) => DropdownMenuItem<ReminderRepeat>(
                      value: r,
                      child: Text(_repeatLabel(r)),
                    ),
                  )
                  .toList(),
              onChanged: (ReminderRepeat? v) =>
                  setState(() => _repeat = v ?? ReminderRepeat.none),
            ),
            const SizedBox(height: 14),
            Row(
              children: <Widget>[
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _pickSound,
                    icon: const Icon(Icons.music_note_outlined),
                    label: Text(_soundPath == null
                        ? 'Escolher som'
                        : 'Som: ${_soundPath!.split(RegExp(r'[\\/]')).last}',
                        overflow: TextOverflow.ellipsis),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filledTonal(
                  onPressed: _testSound,
                  icon: const Icon(Icons.play_arrow),
                  tooltip: 'Testar som',
                ),
              ],
            ),
            const SizedBox(height: 24),
            Row(
              children: <Widget>[
                if (widget.reminder != null)
                  IconButton.filledTonal(
                    onPressed: () {
                      context
                          .read<ReminderController>()
                          .delete(widget.reminder!.id);
                      Navigator.of(context).pop();
                    },
                    icon: const Icon(Icons.delete_outline),
                  ),
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton(
                    onPressed: () { _save(); },
                    child: const Text('Salvar lembrete'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }
}
