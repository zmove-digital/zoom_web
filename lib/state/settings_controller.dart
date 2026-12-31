import 'package:flutter/material.dart';

import '../core/constants.dart';
import '../data/models/app_settings.dart';
import '../data/sync/data_store_port.dart';
import '../services/pin_hash.dart';

class SettingsController extends ChangeNotifier {
  SettingsController(this._store) {
    _loadFromStore(notify: false);
  }

  final DataStorePort _store;
  AppSettings settings = AppSettings();

  void _loadFromStore({bool notify = true}) {
    final Map<String, dynamic> stored = _store.mapOf(DbKeys.settings);
    settings = stored.isEmpty ? AppSettings() : AppSettings.fromJson(stored);
    if (notify) notifyListeners();
  }

  String get currencySymbol =>
      kCurrencySymbols[settings.currencyCode] ?? settings.currencyCode;

  ThemeMode get themeMode {
    switch (settings.themeMode) {
      case AppThemeMode.light:
        return ThemeMode.light;
      case AppThemeMode.dark:
        return ThemeMode.dark;
      case AppThemeMode.system:
        return ThemeMode.system;
    }
  }

  Future<void> update(AppSettings Function(AppSettings) mutate) async {
    settings = mutate(settings);
    await _store.setMap(DbKeys.settings, settings.toJson());
    notifyListeners();
  }

  Future<void> completeOnboarding({
    required String name,
    required String currencyCode,
    required String backupEmail,
  }) {
    return update(
      (AppSettings s) => s.copyWith(
        onboardingDone: true,
        userName: name.trim(),
        currencyCode: currencyCode,
        backupEmail: backupEmail.trim(),
      ),
    );
  }

  Future<void> setThemeMode(AppThemeMode mode) =>
      update((AppSettings s) => s.copyWith(themeMode: mode));

  Future<void> setSeedColor(String hex) =>
      update((AppSettings s) => s.copyWith(seedColorHex: hex));

  Future<void> setAccentColor(String hex) =>
      update((AppSettings s) => s.copyWith(accentColorHex: hex));

  Future<void> setBackgroundImage(String? path) =>
      update((AppSettings s) => s.copyWith(backgroundImagePath: path));

  Future<void> setProfileImage(String? path) =>
      update((AppSettings s) => s.copyWith(profileImagePath: path));

  Future<void> setBackgroundOpacity(double value) =>
      update((AppSettings s) => s.copyWith(backgroundOpacity: value));

  Future<void> setCardOpacity(double value) =>
      update((AppSettings s) => s.copyWith(cardOpacity: value));

  Future<void> setFontScale(double value) =>
      update((AppSettings s) => s.copyWith(fontScale: value));

  Future<void> setRoundedCards(bool value) =>
      update((AppSettings s) => s.copyWith(useRoundedCards: value));

  /// Volta a aparência original (tema, cores, fonte, opacidade) sem apagar
  /// dados financeiros, preferências pessoais, e-mail, moeda ou PIN.
  Future<void> resetAppearance() {
    final AppSettings original = AppSettings();
    return update(
      (AppSettings s) => s.copyWith(
        themeMode: original.themeMode,
        seedColorHex: original.seedColorHex,
        accentColorHex: original.accentColorHex,
        backgroundImagePath: null,
        backgroundOpacity: original.backgroundOpacity,
        cardOpacity: original.cardOpacity,
        fontScale: original.fontScale,
        useRoundedCards: original.useRoundedCards,
        hideBalance: original.hideBalance,
      ),
    );
  }

  Future<void> setSoundEnabled(bool value) =>
      update((AppSettings s) => s.copyWith(soundEnabled: value));

  Future<void> setTapSound(String? path) =>
      update((AppSettings s) => s.copyWith(tapSoundPath: path));

  Future<void> setNotificationSound(String? path) =>
      update((AppSettings s) => s.copyWith(notificationSoundPath: path));

  Future<void> setHaptics(bool value) =>
      update((AppSettings s) => s.copyWith(hapticsEnabled: value));

  Future<void> setNotificationsEnabled(bool value) =>
      update((AppSettings s) => s.copyWith(notificationsEnabled: value));

  Future<void> setBackupEmail(String email) =>
      update((AppSettings s) => s.copyWith(backupEmail: email.trim()));

  Future<void> setBackupReminder({bool? enabled, int? hour, int? minute}) =>
      update(
        (AppSettings s) => s.copyWith(
          backupReminderEnabled: enabled,
          backupReminderHour: hour,
          backupReminderMinute: minute,
        ),
      );

  Future<void> setOverdueReminder({bool? enabled, int? hour, int? minute}) =>
      update(
        (AppSettings s) => s.copyWith(
          overdueReminderEnabled: enabled,
          overdueReminderHour: hour,
          overdueReminderMinute: minute,
        ),
      );

  Future<void> markBackupDone() =>
      update((AppSettings s) => s.copyWith(lastBackupAt: DateTime.now()));

  Future<void> setPin({required bool enabled, String? pin}) {
    final String nextPin = pin ?? '';
    final String salt = nextPin.isEmpty ? '' : PinHash.newSalt();
    final String hash = nextPin.isEmpty ? '' : PinHash.hash(nextPin, salt);
    return update(
      (AppSettings s) => s.copyWith(
        pinEnabled: enabled,
        pin: nextPin,
        pinHash: hash,
        pinSalt: salt,
        pinAttempts: 0,
        pinLockedUntil: null,
      ),
    );
  }

  bool get pinLocked {
    final DateTime? until = settings.pinLockedUntil;
    return until != null && until.isAfter(DateTime.now());
  }

  Duration get pinLockRemaining {
    final DateTime? until = settings.pinLockedUntil;
    if (until == null) return Duration.zero;
    final Duration remaining = until.difference(DateTime.now());
    return remaining.isNegative ? Duration.zero : remaining;
  }

  Future<void> registerFailedPinAttempt() {
    final int next = settings.pinAttempts + 1;
    if (next >= SecurityRules.maxPinAttempts) {
      return update(
        (AppSettings s) => s.copyWith(
          pinAttempts: 0,
          pinLockedUntil: DateTime.now().add(SecurityRules.pinLockout),
        ),
      );
    }
    return update((AppSettings s) => s.copyWith(pinAttempts: next));
  }

  Future<void> clearPinAttempts() => update(
        (AppSettings s) => s.copyWith(pinAttempts: 0, pinLockedUntil: null),
      );

  Future<void> setCurrency(String code) =>
      update((AppSettings s) => s.copyWith(currencyCode: code));

  Future<void> setUserName(String name) =>
      update((AppSettings s) => s.copyWith(userName: name.trim()));

  Future<void> setHideBalance(bool value) =>
      update((AppSettings s) => s.copyWith(hideBalance: value));

  void reload() {
    _loadFromStore();
  }

  void reloadFromStore() => _loadFromStore();
}
