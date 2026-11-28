import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 端末ごとの表示設定。
@immutable
class AppSettings {
  const AppSettings({
    this.themeMode = ThemeMode.light,
    this.weekStartsOnMonday = true,
  });

  final ThemeMode themeMode;
  final bool weekStartsOnMonday;

  /// [DateTime.monday] または [DateTime.sunday]。
  int get firstWeekday =>
      weekStartsOnMonday ? DateTime.monday : DateTime.sunday;

  AppSettings copyWith({ThemeMode? themeMode, bool? weekStartsOnMonday}) =>
      AppSettings(
        themeMode: themeMode ?? this.themeMode,
        weekStartsOnMonday: weekStartsOnMonday ?? this.weekStartsOnMonday,
      );
}

/// 保存先。`main` で SharedPreferences を渡して上書きする（テストでは null のまま）。
final sharedPreferencesProvider = Provider<SharedPreferences?>((ref) => null);

class SettingsNotifier extends Notifier<AppSettings> {
  static const _themeKey = 'themeMode';
  static const _weekKey = 'weekStartsOnMonday';

  SharedPreferences? get _prefs => ref.read(sharedPreferencesProvider);

  @override
  AppSettings build() {
    final prefs = ref.watch(sharedPreferencesProvider);
    if (prefs == null) return const AppSettings();
    final theme = prefs.getString(_themeKey);
    return AppSettings(
      themeMode:
          ThemeMode.values.where((m) => m.name == theme).firstOrNull ??
          ThemeMode.light,
      weekStartsOnMonday: prefs.getBool(_weekKey) ?? true,
    );
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    state = state.copyWith(themeMode: mode);
    await _prefs?.setString(_themeKey, mode.name);
  }

  Future<void> setWeekStartsOnMonday(bool value) async {
    state = state.copyWith(weekStartsOnMonday: value);
    await _prefs?.setBool(_weekKey, value);
  }
}

final settingsProvider = NotifierProvider<SettingsNotifier, AppSettings>(
  SettingsNotifier.new,
);
