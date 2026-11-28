import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../data/providers.dart';
import 'addons/addons_screen.dart';
import 'calendar/day_timeline_screen.dart';
import 'calendar/week_screen.dart';
import 'todo/inbox_screen.dart';

class HomeTab extends Notifier<int> {
  @override
  int build() => 0;
  void set(int index) => state = index;
}

final homeTabProvider = NotifierProvider<HomeTab, int>(HomeTab.new);

/// 下部タブ：今日／週／受信箱／アドオン。
class HomeShell extends ConsumerWidget {
  const HomeShell({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final index = ref.watch(homeTabProvider);
    final inboxCount = ref.watch(inboxProvider).length;

    return Scaffold(
      body: IndexedStack(
        index: index,
        children: const [
          DayTimelineScreen(),
          WeekScreen(),
          InboxScreen(),
          AddonsScreen(),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: index,
        onDestinationSelected: ref.read(homeTabProvider.notifier).set,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        height: 64,
        destinations: [
          const NavigationDestination(
            icon: Icon(Icons.view_day_outlined),
            selectedIcon: Icon(Icons.view_day_rounded),
            label: '日',
          ),
          const NavigationDestination(
            icon: Icon(Icons.view_week_outlined),
            selectedIcon: Icon(Icons.view_week_rounded),
            label: '週',
          ),
          NavigationDestination(
            icon: Badge(
              isLabelVisible: inboxCount > 0,
              label: Text('$inboxCount'),
              child: const Icon(Icons.inbox_outlined),
            ),
            selectedIcon: Badge(
              isLabelVisible: inboxCount > 0,
              label: Text('$inboxCount'),
              child: const Icon(Icons.inbox_rounded),
            ),
            label: '受信箱',
          ),
          const NavigationDestination(
            icon: Icon(Icons.extension_outlined),
            selectedIcon: Icon(Icons.extension_rounded),
            label: 'アドオン',
          ),
        ],
      ),
    );
  }
}
