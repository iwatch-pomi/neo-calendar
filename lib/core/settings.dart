import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 端末ごとの表示設定。
@immutable
class AppSettings {
  const AppSettings({this.weekStartsOnMonday = true});

  final bool weekStartsOnMonday;

  /// [DateTime.monday] または [DateTime.sunday]。
  int get firstWeekday =>
      weekStartsOnMonday ? DateTime.monday : DateTime.sunday;

  AppSettings copyWith({bool? weekStartsOnMonday}) => AppSettings(
    weekStartsOnMonday: weekStartsOnMonday ?? this.weekStartsOnMonday,
  );
}

/// 保存先。`main` で SharedPreferences を渡して上書きする（テストでは null のまま）。
final sharedPreferencesProvider = Provider<SharedPreferences?>((ref) => null);

class SettingsNotifier extends Notifier<AppSettings> {
  static const _weekKey = 'weekStartsOnMonday';

  SharedPreferences? get _prefs => ref.read(sharedPreferencesProvider);

  @override
  AppSettings build() {
    final prefs = ref.watch(sharedPreferencesProvider);
    if (prefs == null) return const AppSettings();
    return AppSettings(weekStartsOnMonday: prefs.getBool(_weekKey) ?? true);
  }

  Future<void> setWeekStartsOnMonday(bool value) async {
    state = state.copyWith(weekStartsOnMonday: value);
    await _prefs?.setBool(_weekKey, value);
  }
}

final settingsProvider = NotifierProvider<SettingsNotifier, AppSettings>(
  SettingsNotifier.new,
);
