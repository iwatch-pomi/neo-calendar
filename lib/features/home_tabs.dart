import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/settings.dart';
import 'addons/addon.dart';
import 'addons/addon_registry.dart';
import 'addons/ai/ai_models.dart';

/// 開いているタブ（タブの ID）。並び順や、タブに出ているかどうかとは別。
class HomeTab extends Notifier<String> {
  static const home = 'home';
  static const tasks = 'tasks';
  static const calendar = 'calendar';
  static const addons = 'addons';
  static const settings = 'settings';

  /// AIアシスタントをオンにしたときだけ出るタブ。
  /// アドオンのタブの ID は、アドオンの ID と同じ。
  static const ai = aiAddonId;

  @override
  String build() => home;
  void set(String id) => state = id;
}

final homeTabProvider = NotifierProvider<HomeTab, String>(HomeTab.new);

/// タブに出せる数。これより多いと、スマホで文字が入りきらない。
const maxHomeTabs = 6;

/// 隠せないタブ（予定を開いたときの行き先と、隠した画面を開く場所）。
const requiredHomeTabs = {HomeTab.home, HomeTab.settings};

/// タブ1つ分の見た目。
class HomeTabInfo {
  const HomeTabInfo({
    required this.id,
    required this.label,
    required this.icon,
    required this.selectedIcon,
    this.addon,
  });

  final String id;
  final String label;
  final IconData icon;
  final IconData selectedIcon;

  /// アドオンの画面のタブなら、そのアドオン。
  final CalendarAddon? addon;

  bool get required => requiredHomeTabs.contains(id);
}

/// タブにできるすべての画面。並びは初期設定の順。
///
/// アドオンは [CalendarAddon.tabLabel] のあるものだけ
/// （予定の自動調整など、ほかの画面の中で働くものは含まない）。
final List<HomeTabInfo> allHomeTabs = [
  const HomeTabInfo(
    id: HomeTab.home,
    label: 'ホーム',
    icon: Icons.home_outlined,
    selectedIcon: Icons.home_rounded,
  ),
  const HomeTabInfo(
    id: HomeTab.tasks,
    label: 'タスク',
    icon: Icons.check_circle_outline_rounded,
    selectedIcon: Icons.check_circle_rounded,
  ),
  const HomeTabInfo(
    id: HomeTab.calendar,
    label: 'カレンダー',
    icon: Icons.calendar_month_outlined,
    selectedIcon: Icons.calendar_month_rounded,
  ),
  // 初期設定で出る AI を先に、ほかのアドオンをあとに並べる
  for (final ai in [true, false])
    for (final a in addonRegistry)
      if (a.tabLabel != null && (a.id == HomeTab.ai) == ai)
        HomeTabInfo(
          id: a.id,
          label: a.tabLabel!,
          icon: ai ? Icons.auto_awesome_outlined : a.icon,
          selectedIcon: a.icon,
          addon: a,
        ),
  const HomeTabInfo(
    id: HomeTab.addons,
    label: 'アドオン',
    icon: Icons.extension_outlined,
    selectedIcon: Icons.extension_rounded,
  ),
  const HomeTabInfo(
    id: HomeTab.settings,
    label: '設定',
    icon: Icons.settings_outlined,
    selectedIcon: Icons.settings_rounded,
  ),
];

/// 出すタブと、隠している画面（どちらも並び順）。
@immutable
class HomeTabs {
  const HomeTabs({required this.shown, required this.hidden});
  final List<HomeTabInfo> shown;
  final List<HomeTabInfo> hidden;

  bool get full => shown.length >= maxHomeTabs;
}

/// 保存した並びから、いま出すタブを決める。
///
/// [available] は、いま使える画面（オフのアドオンは含まない）。
/// 保存した並びにない画面は、はじめから出すもの（ホームなどと AI）だけを初期設定の位置に足し、
/// ほかのアドオンは隠した側に置く。
HomeTabs resolveHomeTabs({
  required List<HomeTabInfo> available,
  List<String>? savedShown,
  List<String> savedHidden = const [],
}) {
  final byId = {for (final t in available) t.id: t};
  final shown = [
    for (final id in {...?savedShown}) ?byId[id],
  ];
  // 多すぎるとき（オフにしていたアドオンをまたオンにしたなど）は、後ろの隠せるものから外す
  while (shown.length > maxHomeTabs) {
    shown.removeAt(shown.lastIndexWhere((t) => !t.required));
  }
  for (final (i, tab) in available.indexed) {
    if (shown.contains(tab)) continue;
    final byDefault = tab.addon == null || tab.id == HomeTab.ai;
    final known =
        savedHidden.contains(tab.id) || (savedShown?.contains(tab.id) ?? false);
    if (!tab.required && (!byDefault || known || shown.length >= maxHomeTabs)) {
      continue;
    }
    // 初期設定の順で、すぐ前にある画面の次に入れる
    final before = available.take(i).toList().reversed;
    final at = before.map(shown.indexOf).where((j) => j >= 0).firstOrNull;
    shown.insert(at == null ? 0 : at + 1, tab);
  }
  return HomeTabs(
    shown: List.unmodifiable(shown),
    hidden: List.unmodifiable(available.where((t) => !shown.contains(t))),
  );
}

/// 保存する並び。いまオフのアドオンも、前にいた位置のまま残す（オンに戻すと元の位置に出る）。
List<String> mergeUnavailableTabs({
  required List<String> shown,
  required List<String> previous,
  required Set<String> available,
}) {
  final result = [...shown];
  for (final (i, id) in previous.indexed) {
    if (available.contains(id) || result.contains(id)) continue;
    final at = i == 0 ? -1 : result.indexOf(previous[i - 1]);
    result.insert(i > 0 && at < 0 ? result.length : at + 1, id);
  }
  return result;
}

/// いま使える画面（アドオンはオンにしているものだけ）。
final availableHomeTabsProvider = Provider<List<HomeTabInfo>>((ref) {
  final enabled = {for (final a in ref.watch(enabledAddonsProvider)) a.id};
  return [
    for (final t in allHomeTabs)
      if (t.addon == null || enabled.contains(t.id)) t,
  ];
});

final homeTabsProvider = Provider<HomeTabs>((ref) {
  final (shown, hidden) = ref.watch(
    settingsProvider.select((s) => (s.shownTabs, s.hiddenTabs)),
  );
  return resolveHomeTabs(
    available: ref.watch(availableHomeTabsProvider),
    savedShown: shown,
    savedHidden: hidden,
  );
});

/// タブの並びを変える操作。
final homeTabsEditorProvider = Provider<HomeTabsEditor>(HomeTabsEditor.new);

class HomeTabsEditor {
  HomeTabsEditor(this._ref);
  final Ref _ref;

  HomeTabs get _tabs => _ref.read(homeTabsProvider);

  Future<void> move(int from, int to) {
    final shown = [..._tabs.shown];
    shown.insert(to, shown.removeAt(from));
    return _save(shown);
  }

  Future<void> hide(HomeTabInfo tab) async {
    if (tab.required) return;
    await _save([
      for (final t in _tabs.shown)
        if (t != tab) t,
    ]);
  }

  /// タブに出す。「設定」がいちばん後ろなら、その前に入れる。
  Future<void> show(HomeTabInfo tab) async {
    final shown = [..._tabs.shown];
    if (_tabs.full || shown.contains(tab)) return;
    final last = shown.isNotEmpty && shown.last.id == HomeTab.settings;
    shown.insert(shown.length - (last ? 1 : 0), tab);
    await _save(shown);
  }

  Future<void> reset() =>
      _ref.read(settingsProvider.notifier).setHomeTabs(null, const []);

  Future<void> _save(List<HomeTabInfo> shown) {
    final available = _ref.read(availableHomeTabsProvider);
    final ids = {for (final t in available) t.id};
    final settings = _ref.read(settingsProvider);
    return _ref.read(settingsProvider.notifier).setHomeTabs(
      mergeUnavailableTabs(
        shown: [for (final t in shown) t.id],
        previous: settings.shownTabs ?? const [],
        available: ids,
      ),
      [
        for (final t in available)
          if (!shown.contains(t)) t.id,
        for (final id in settings.hiddenTabs)
          if (!ids.contains(id)) id,
      ],
    );
  }
}
