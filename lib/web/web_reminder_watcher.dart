import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/utils/formatters.dart';
import '../data/models/reminder.dart';
import '../services/sound_service.dart';
import '../state/reminder_controller.dart';
import '../state/settings_controller.dart';

/// No navegador, notificações nativas não estão disponíveis. Este widget
/// verifica os lembretes localmente e emite um aviso visual e sonoro quando
/// um deles vence (respeitando repetição e o som configurado).
class WebReminderWatcher extends StatefulWidget {
  const WebReminderWatcher({super.key, required this.child});

  final Widget child;

  @override
  State<WebReminderWatcher> createState() => _WebReminderWatcherState();
}

class _WebReminderWatcherState extends State<WebReminderWatcher> {
  final Set<String> _fired = <String>{};
  String? _beepUrl;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _check();
    });
    Future<void>.delayed(const Duration(seconds: 10), () {
      if (mounted) _check();
    });
  }

  void _check() {
    final ReminderController controller = context.read<ReminderController>();
    final DateTime now = DateTime.now();
    final List<Reminder> dueNow = <Reminder>[];

    for (final Reminder r in controller.reminders) {
      if (!r.enabled) continue;
      final DateTime? due = _dueOccurrence(r, now);
      if (due == null) continue;
      final int diff = now.difference(due).inSeconds;
      final String key = '${r.id}_${due.millisecondsSinceEpoch}';
      if (diff >= 0 && diff <= 120 && !_fired.contains(key)) {
        _fired.add(key);
        dueNow.add(r);
      }
    }

    if (dueNow.isNotEmpty && mounted) {
      _notify(dueNow.first);
    }

    if (mounted) {
      Future<void>.delayed(const Duration(seconds: 10), () {
        if (mounted) _check();
      });
    }
  }

  DateTime? _dueOccurrence(Reminder r, DateTime now) {
    switch (r.repeat) {
      case ReminderRepeat.none:
        return r.dateTime;
      case ReminderRepeat.daily:
        return DateTime(
          now.year,
          now.month,
          now.day,
          r.dateTime.hour,
          r.dateTime.minute,
        );
      case ReminderRepeat.weekly:
        final int delta = (now.weekday - r.dateTime.weekday + 7) % 7;
        final DateTime day = DateTime(now.year, now.month, now.day)
            .subtract(Duration(days: delta));
        return DateTime(
          day.year,
          day.month,
          day.day,
          r.dateTime.hour,
          r.dateTime.minute,
        );
      case ReminderRepeat.monthly:
        final int daysInMonth =
            DateTime(now.year, now.month + 1, 0).day;
        final int day = math.min(r.dateTime.day, daysInMonth);
        return DateTime(
          now.year,
          now.month,
          day,
          r.dateTime.hour,
          r.dateTime.minute,
        );
    }
  }

  Future<void> _notify(Reminder reminder) async {
    final SettingsController settings = context.read<SettingsController>();
    if (settings.settings.soundEnabled) {
      final SoundService sound = context.read<SoundService>();
      if (reminder.soundPath != null && reminder.soundPath!.isNotEmpty) {
        await sound.playFile(reminder.soundPath!);
      } else {
        _beepUrl ??= _buildBeepDataUrl();
        await sound.playFile(_beepUrl!);
      }
    }
    if (!mounted) return;
    showDialog<void>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Row(
          children: <Widget>[
            const Icon(Icons.alarm_rounded, color: Colors.deepPurpleAccent),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                reminder.title.isEmpty ? 'Lembrete do ZOOM' : reminder.title,
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            if (reminder.message.isNotEmpty) ...<Widget>[
              Text(reminder.message),
              const SizedBox(height: 8),
            ],
            Text(
              'Aviso de ${DateHelpers.dateTime.format(reminder.dateTime)}',
              style: const TextStyle(fontSize: 12),
            ),
          ],
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  static String _buildBeepDataUrl() {
    const int sampleRate = 22050;
    const int durationMs = 500;
    const int count = sampleRate * durationMs ~/ 1000;
    final Uint8List pcm = Uint8List(count * 2);
    for (int i = 0; i < count; i++) {
      final double t = i / sampleRate;
      final double envelope =
          math.min(1.0, t * 40) * math.min(1.0, (durationMs / 1000 - t) * 12);
      final double sample =
          math.sin(2 * math.pi * 880 * t) * envelope.clamp(0.0, 1.0) * 0.45;
      final int value = (sample * 32767).toInt();
      pcm[2 * i] = value & 0xff;
      pcm[2 * i + 1] = (value >> 8) & 0xff;
    }
    final Uint8List wav = Uint8List(44 + pcm.length);
    final ByteData data = ByteData.sublistView(wav);
    void writeStr(int offset, String s) {
      for (int i = 0; i < s.length; i++) {
        wav[offset + i] = s.codeUnitAt(i);
      }
    }

    writeStr(0, 'RIFF');
    data.setUint32(4, 36 + pcm.length, Endian.little);
    writeStr(8, 'WAVE');
    writeStr(12, 'fmt ');
    data.setUint32(16, 16, Endian.little);
    data.setUint16(20, 1, Endian.little);
    data.setUint16(22, 1, Endian.little);
    data.setUint32(24, sampleRate, Endian.little);
    data.setUint32(28, sampleRate * 2, Endian.little);
    data.setUint16(32, 2, Endian.little);
    data.setUint16(34, 16, Endian.little);
    writeStr(36, 'data');
    data.setUint32(40, pcm.length, Endian.little);
    wav.setRange(44, 44 + pcm.length, pcm);
    return 'data:audio/wav;base64,${base64Encode(wav)}';
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
