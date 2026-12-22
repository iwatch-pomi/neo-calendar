import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// ホームの予定の見せ方。
enum HomeView {
  /// 時刻と予定カードを縦に並べる一覧。
  list,

  /// 時間の長さに比例した縦のタイムライン（ドラッグで移動・長さ変更）。既定。
  timeline,
}

/// ホームに出す期間（1日・1週間・1ヶ月）。
enum HomeSpan {
  day('日', '1日'),
  week('週', '1週間'),
  month('月', '1ヶ月');

  const HomeSpan(this.label, this.spokenLabel);
  final String label;

  /// 読み上げ用の名前。
  final String spokenLabel;
}

/// 端末ごとの表示設定。
@immutable
class AppSettings {
  const AppSettings({
    this.weekStartsOnMonday = true,
    this.homeView = HomeView.timeline,
    this.homeSpan = HomeSpan.day,
  });

  final bool weekStartsOnMonday;
  final HomeView homeView;
  final HomeSpan homeSpan;

  /// [DateTime.monday] または [DateTime.sunday]。
  int get firstWeekday =>
      weekStartsOnMonday ? DateTime.monday : DateTime.sunday;

  AppSettings copyWith({
    bool? weekStartsOnMonday,
    HomeView? homeView,
    HomeSpan? homeSpan,
  }) => AppSettings(
    weekStartsOnMonday: weekStartsOnMonday ?? this.weekStartsOnMonday,
    homeView: homeView ?? this.homeView,
    homeSpan: homeSpan ?? this.homeSpan,
  );
}

/// 保存先。`main` で SharedPreferences を渡して上書きする（テストでは null のまま）。
final sharedPreferencesProvider = Provider<SharedPreferences?>((ref) => null);

class SettingsNotifier extends Notifier<AppSettings> {
  static const _weekKey = 'weekStartsOnMonday';
  static const _homeViewKey = 'homeView';
  static const _homeSpanKey = 'homeSpan';

  SharedPreferences? get _prefs => ref.read(sharedPreferencesProvider);

  @override
  AppSettings build() {
    final prefs = ref.watch(sharedPreferencesProvider);
    if (prefs == null) return const AppSettings();
    final view = prefs.getString(_homeViewKey);
    final span = prefs.getString(_homeSpanKey);
    return AppSettings(
      weekStartsOnMonday: prefs.getBool(_weekKey) ?? true,
      homeView:
          HomeView.values.where((v) => v.name == view).firstOrNull ??
          HomeView.timeline,
      homeSpan:
          HomeSpan.values.where((v) => v.name == span).firstOrNull ??
          HomeSpan.day,
    );
  }

  Future<void> setWeekStartsOnMonday(bool value) async {
    state = state.copyWith(weekStartsOnMonday: value);
    await _prefs?.setBool(_weekKey, value);
  }

  Future<void> setHomeSpan(HomeSpan span) async {
    state = state.copyWith(homeSpan: span);
    await _prefs?.setString(_homeSpanKey, span.name);
  }

  Future<void> setHomeView(HomeView view) async {
    state = state.copyWith(homeView: view);
    await _prefs?.setString(_homeViewKey, view.name);
  }
}

final settingsProvider = NotifierProvider<SettingsNotifier, AppSettings>(
  SettingsNotifier.new,
);
