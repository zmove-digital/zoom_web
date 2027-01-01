import 'package:flutter/material.dart';

import '../core/constants.dart';
import '../data/models/app_settings.dart';
import '../data/sync/data_store_port.dart';

class SettingsController extends ChangeNotifier {
  SettingsController(this._store) {
    _loadFromStore(notify: false);
    // Observa o store para saber quando o snapshot inicial carregou
    _store.store?.addListener(_onStoreChanged);
  }

  final DataStorePort _store;
  AppSettings settings = AppSettings();

  /// Indica se as configurações já carregaram do Supabase (snapshot inicial).
  bool get settingsLoaded => _store.canWrite;

  void _onStoreChanged() {
    // Notifica quando o store carrega/atualiza (ex.: snapshot inicial do Supabase)
    notifyListeners();
  }

  @override
  void dispose() {
    _store.store?.removeListener(_onStoreChanged);
    super.dispose();
  }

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

  /// Marca onboarding como concluído (usado ao restaurar seed padrão).
  Future<void> setOnboardingDone(bool done) {
    return update((AppSettings s) => s.copyWith(onboardingDone: done));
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
  /// dados financeiros, preferências pessoais, e-mail ou moeda.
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
