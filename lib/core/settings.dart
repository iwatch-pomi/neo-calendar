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
    this.shownTabs,
    this.hiddenTabs = const [],
  });

  final bool weekStartsOnMonday;
  final HomeView homeView;
  final HomeSpan homeSpan;

  /// 下のタブに出す画面の ID（並び順）。null なら初期設定の並び。
  final List<String>? shownTabs;

  /// 自分で隠した画面の ID。
  final List<String> hiddenTabs;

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
    shownTabs: shownTabs,
    hiddenTabs: hiddenTabs,
  );

  AppSettings withTabs(List<String>? shown, List<String> hidden) => AppSettings(
    weekStartsOnMonday: weekStartsOnMonday,
    homeView: homeView,
    homeSpan: homeSpan,
    shownTabs: shown,
    hiddenTabs: hidden,
  );
}

/// 保存先。`main` で SharedPreferences を渡して上書きする（テストでは null のまま）。
final sharedPreferencesProvider = Provider<SharedPreferences?>((ref) => null);

class SettingsNotifier extends Notifier<AppSettings> {
  static const _weekKey = 'weekStartsOnMonday';
  static const _homeViewKey = 'homeView';
  static const _homeSpanKey = 'homeSpan';
  static const _shownTabsKey = 'homeTabs.shown';
  static const _hiddenTabsKey = 'homeTabs.hidden';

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
      shownTabs: prefs.getStringList(_shownTabsKey),
      hiddenTabs: prefs.getStringList(_hiddenTabsKey) ?? const [],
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

  /// タブの並びと、隠した画面を保存する。[shown] が null なら初期設定に戻す。
  Future<void> setHomeTabs(List<String>? shown, List<String> hidden) async {
    state = state.withTabs(shown, hidden);
    final prefs = _prefs;
    if (prefs == null) return;
    if (shown == null) {
      await prefs.remove(_shownTabsKey);
      await prefs.remove(_hiddenTabsKey);
    } else {
      await prefs.setStringList(_shownTabsKey, shown);
      await prefs.setStringList(_hiddenTabsKey, hidden);
    }
  }

  Future<void> setHomeView(HomeView view) async {
    state = state.copyWith(homeView: view);
    await _prefs?.setString(_homeViewKey, view.name);
  }
}

final settingsProvider = NotifierProvider<SettingsNotifier, AppSettings>(
  SettingsNotifier.new,
);
