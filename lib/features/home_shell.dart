import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/theme.dart';
import '../data/providers.dart';
import 'addons/addons_screen.dart';
import 'calendar/calendar_screen.dart';
import 'calendar/day_timeline_screen.dart';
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

    Widget badged(IconData icon) => Badge(
      isLabelVisible: inboxCount > 0,
      backgroundColor: neo.fixed,
      label: Text('$inboxCount'),
      child: Icon(icon),
    );

    return Scaffold(
      body: IndexedStack(
        index: index,
        children: const [
          DayTimelineScreen(),
          TasksScreen(),
          CalendarScreen(),
          AddonsScreen(),
          SettingsScreen(),
        ],
      ),
      bottomNavigationBar: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: neo.grid)),
        ),
        child: NavigationBar(
          selectedIndex: index,
          onDestinationSelected: ref.read(homeTabProvider.notifier).set,
          labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
          destinations: [
            const NavigationDestination(
              icon: Icon(Icons.home_outlined),
              selectedIcon: Icon(Icons.home_rounded),
              label: 'ホーム',
            ),
            NavigationDestination(
              icon: badged(Icons.check_circle_outline_rounded),
              selectedIcon: badged(Icons.check_circle_rounded),
              label: 'タスク',
            ),
            const NavigationDestination(
              icon: Icon(Icons.calendar_month_outlined),
              selectedIcon: Icon(Icons.calendar_month_rounded),
              label: 'カレンダー',
            ),
            const NavigationDestination(
              icon: Icon(Icons.extension_outlined),
              selectedIcon: Icon(Icons.extension_rounded),
              label: 'アドオン',
            ),
            const NavigationDestination(
              icon: Icon(Icons.settings_outlined),
              selectedIcon: Icon(Icons.settings_rounded),
              label: '設定',
            ),
          ],
        ),
      ),
    );
  }
}
