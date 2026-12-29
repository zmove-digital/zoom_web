import 'package:flutter/material.dart';

import '../core/constants.dart';
import '../data/models/reminder.dart';
import '../data/sync/data_store_port.dart';

typedef ReminderScheduler = Future<void> Function(List<Reminder> reminders);

class ReminderController extends ChangeNotifier {
  ReminderController(this._store) {
    _load(notify: false);
  }

  final DataStorePort _store;
  List<Reminder> reminders = <Reminder>[];
  ReminderScheduler? scheduler;

  void _load({bool notify = true}) {
    reminders = _store.listOf(DbKeys.reminders).map(Reminder.fromJson).toList();
    if (notify) notifyListeners();
  }

  List<Reminder> get upcoming {
    final List<Reminder> list = List<Reminder>.from(reminders)
      ..sort((Reminder a, Reminder b) => a.dateTime.compareTo(b.dateTime));
    return list;
  }

  int get activeCount => reminders.where((Reminder r) => r.enabled).length;

  Future<void> add(Reminder r) async {
    reminders.add(r);
    await _persist();
    notifyListeners();
    await _reschedule();
  }

  Future<void> update(Reminder r) async {
    final int index = reminders.indexWhere((Reminder e) => e.id == r.id);
    if (index >= 0) {
      reminders[index] = r;
      await _persist();
      notifyListeners();
      await _reschedule();
    }
  }

  Future<void> toggle(Reminder r, bool enabled) {
    return update(r.copyWith(enabled: enabled));
  }

  Future<void> delete(String id) async {
    final Set<String> before = reminders.map((Reminder r) => r.id).toSet();
    reminders.removeWhere((Reminder r) => r.id == id);
    await _persist(previousIds: before);
    notifyListeners();
    await _reschedule();
  }

  Future<void> replaceAll(List<Reminder> value) async {
    final Set<String> before = reminders.map((Reminder r) => r.id).toSet();
    reminders = value;
    await _persist(previousIds: before);
    notifyListeners();
    await _reschedule();
  }

  Future<void> rescheduleAll() => _reschedule();

  Future<void> _reschedule() async {
    if (scheduler != null) {
      await scheduler!(reminders);
    }
  }

  Future<void> _persist({Set<String>? previousIds}) => _store.setListDiff(
        DbKeys.reminders,
        reminders.map((Reminder e) => e.toJson()).toList(),
        previousIds: previousIds ?? reminders.map((Reminder e) => e.id).toSet(),
      );

  void reload() => _load();
  void reloadFromStore() => _load();
}
