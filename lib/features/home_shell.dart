import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/theme.dart';
import '../data/providers.dart';
import 'addons/addons_screen.dart';
import 'addons/google_calendar/google_calendar_auto_sync.dart';
import 'addons/routine/routine_addon.dart';
import 'addons/store/store_links.dart';
import 'calendar/calendar_screen.dart';
import 'calendar/day_timeline_screen.dart';
import 'notifications/notification_scheduler.dart';
import 'settings/settings_screen.dart';
import 'todo/tasks_screen.dart';

/// 下部タブの選択状態。
class HomeTab extends Notifier<int> {
  static const home = 0;
  static const tasks = 1;
  static const calendar = 2;
  static const addons = 3;
  static const settings = 4;

  @override
  int build() => home;
  void set(int index) => state = index;
}

final homeTabProvider = NotifierProvider<HomeTab, int>(HomeTab.new);

/// 下部タブ：ホーム／タスク／カレンダー／アドオン／設定。
class HomeShell extends ConsumerWidget {
  const HomeShell({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final neo = context.neo;
    final index = ref.watch(homeTabProvider);
    final inboxCount = ref.watch(inboxProvider).length;

    const tabs = [
      (Icons.home_outlined, Icons.home_rounded, 'ホーム'),
      (Icons.check_circle_outline_rounded, Icons.check_circle_rounded, 'タスク'),
      (Icons.calendar_month_outlined, Icons.calendar_month_rounded, 'カレンダー'),
      (Icons.extension_outlined, Icons.extension_rounded, 'アドオン'),
      (Icons.settings_outlined, Icons.settings_rounded, '設定'),
    ];

    return Scaffold(
      body: GoogleCalendarAutoSync(
        child: RoutineAutoExtend(
          child: NotificationScheduler(
            child: StoreLinkHandler(
              child: IndexedStack(
                index: index,
                children: const [
                  DayTimelineScreen(),
                  TasksScreen(),
                  CalendarScreen(),
                  AddonsScreen(),
                  SettingsScreen(),
                ],
              ),
            ),
          ),
        ),
      ),
      // 白地に細い線。選択中のタブだけ緑のアイコン・文字・下線
      bottomNavigationBar: DecoratedBox(
        decoration: BoxDecoration(
          color: neo.card,
          border: Border(top: BorderSide(color: neo.line)),
        ),
        child: SafeArea(
          top: false,
          child: SizedBox(
            height: 60,
            child: Row(
              children: [
                for (final (i, (icon, selectedIcon, label)) in tabs.indexed)
                  Expanded(
                    child: _TabItem(
                      icon: i == index ? selectedIcon : icon,
                      label: label,
                      selected: i == index,
                      badge: i == HomeTab.tasks && inboxCount > 0,
                      onTap: () => ref.read(homeTabProvider.notifier).set(i),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _TabItem extends StatelessWidget {
  const _TabItem({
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
