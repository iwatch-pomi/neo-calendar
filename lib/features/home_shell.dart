import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/responsive.dart';
import '../core/theme.dart';
import '../data/providers.dart';
import 'addons/addon_registry.dart';
import 'addons/addons_screen.dart';
import 'addons/ai/ai_chat_screen.dart';
import 'addons/ai/ai_models.dart';
import 'addons/google_calendar/google_calendar_auto_sync.dart';
import 'addons/routine/routine_addon.dart';
import 'addons/store/store_links.dart';
import 'calendar/calendar_screen.dart';
import 'calendar/day_timeline_screen.dart';
import 'notifications/notification_scheduler.dart';
import 'settings/settings_screen.dart';
import 'todo/tasks_screen.dart';

/// 下部タブの選択状態（タブの ID。並び順ではない）。
class HomeTab extends Notifier<int> {
  static const home = 0;
  static const tasks = 1;
  static const calendar = 2;
  static const addons = 3;
  static const settings = 4;

  /// AIアシスタントをオンにしたときだけ出るタブ。
  static const ai = 5;

  @override
  int build() => home;
  void set(int index) => state = index;
}

final homeTabProvider = NotifierProvider<HomeTab, int>(HomeTab.new);

/// 下部タブ：ホーム／タスク／カレンダー／（AI）／アドオン／設定。
/// AI のタブは、アドオン「AIアシスタント」がオンのときだけ出る。
class HomeShell extends ConsumerWidget {
  const HomeShell({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final neo = context.neo;
    final aiOn = ref.watch(addonIsEnabledProvider(aiAddonId));
    final selected = ref.watch(homeTabProvider);
    final inboxCount = ref.watch(inboxProvider).length;

    final tabs = [
      (HomeTab.home, Icons.home_outlined, Icons.home_rounded, 'ホーム'),
      (
        HomeTab.tasks,
        Icons.check_circle_outline_rounded,
        Icons.check_circle_rounded,
        'タスク',
      ),
      (
        HomeTab.calendar,
        Icons.calendar_month_outlined,
        Icons.calendar_month_rounded,
        'カレンダー',
      ),
      if (aiOn)
        (
          HomeTab.ai,
          Icons.auto_awesome_outlined,
          Icons.auto_awesome_rounded,
          'AI',
        ),
      (
        HomeTab.addons,
        Icons.extension_outlined,
        Icons.extension_rounded,
        'アドオン',
      ),
      (HomeTab.settings, Icons.settings_outlined, Icons.settings_rounded, '設定'),
    ];
    // AI をオフにしたときに AI のタブを開いていたら、ホームに戻す
    final index = tabs.any((t) => t.$1 == selected) ? selected : HomeTab.home;

    final wide = Responsive.isWide(context);
    final pages = GoogleCalendarAutoSync(
      child: RoutineAutoExtend(
        child: NotificationScheduler(
          child: StoreLinkHandler(
            // 並びはタブの ID の順（表示の順とは別）。タブを足しても各画面の状態は残る
            child: IndexedStack(
              index: index,
              children: [
                // ホーム（1日・1ヶ月）とカレンダーは広い画面を生かし、ほかは読みやすい幅にする
                const ReadableWidth(maxWidth: 1400, child: DayTimelineScreen()),
                const ReadableWidth(child: TasksScreen()),
                const ReadableWidth(maxWidth: 960, child: CalendarScreen()),
                const ReadableWidth(child: AddonsScreen()),
                const ReadableWidth(child: SettingsScreen()),
                // AI の画面は、はじめてタブを開いたときに作る（履歴の読み込みなどを遅らせる）
                _LazyTab(
                  active: aiOn && index == HomeTab.ai,
                  child: const ReadableWidth(child: AiChatScreen()),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    final items = [
      for (final (id, icon, selectedIcon, label) in tabs)
        _TabItem(
          key: ValueKey('tab-$id'),
          icon: id == index ? selectedIcon : icon,
          label: label,
          selected: id == index,
          badge: id == HomeTab.tasks && inboxCount > 0,
          onTap: () => ref.read(homeTabProvider.notifier).set(id),
        ),
    ];

    // 幅をまたいでも各画面の状態が消えないよう、画面の部分は同じキーで置く
    return Scaffold(
      body: Row(
        children: [
          // タブレット・PC：タブを左に縦に並べる
          if (wide)
            DecoratedBox(
              key: const ValueKey('side-tabs'),
              decoration: BoxDecoration(
                color: neo.card,
                border: Border(right: BorderSide(color: neo.line)),
              ),
              child: SafeArea(
                right: false,
                child: SizedBox(
                  width: 84,
                  child: Column(
                    children: [
                      const SizedBox(height: 12),
                      for (final item in items)
                        SizedBox(height: 68, child: item),
                    ],
                  ),
                ),
              ),
            ),
          Expanded(key: const ValueKey('pages'), child: pages),
        ],
      ),
      // スマホ：白地に細い線。選択中のタブだけ緑のアイコン・文字・下線
      bottomNavigationBar: wide
          ? null
          : DecoratedBox(
              decoration: BoxDecoration(
                color: neo.card,
                border: Border(top: BorderSide(color: neo.line)),
              ),
              child: SafeArea(
                top: false,
                child: SizedBox(
                  height: 60,
                  child: Row(
                    children: [for (final item in items) Expanded(child: item)],
                  ),
                ),
              ),
            ),
    );
  }
}

/// はじめて [active] になるまで中身を作らないタブ。
class _LazyTab extends StatefulWidget {
  const _LazyTab({required this.active, required this.child});
  final bool active;
  final Widget child;

  @override
  State<_LazyTab> createState() => _LazyTabState();
}

class _LazyTabState extends State<_LazyTab> {
  bool _built = false;

  @override
  Widget build(BuildContext context) {
    if (widget.active) _built = true;
    return _built ? widget.child : const SizedBox.shrink();
  }
}

class _TabItem extends StatelessWidget {
  const _TabItem({
    super.key,
    required this.icon,
    required this.label,
    required this.selected,
    required this.badge,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;

  /// 未配置のタスクがあることを示す小さな緑の丸。
  final bool badge;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final neo = context.neo;
    final color = selected ? neo.primary : neo.subtle;
    return InkResponse(
      onTap: onTap,
      highlightShape: BoxShape.rectangle,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Stack(
            clipBehavior: Clip.none,
            children: [
              Icon(icon, color: color, size: 24),
              if (badge)
                Positioned(
                  right: -3,
                  top: -1,
                  child: Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: neo.primary,
                      shape: BoxShape.circle,
                      border: Border.all(color: neo.card, width: 1.5),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 3),
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              color: color,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
          const SizedBox(height: 4),
          AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            width: selected ? 22 : 0,
            height: 2.5,
            decoration: BoxDecoration(
              color: neo.primary,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
        ],
      ),
    );
  }
}
