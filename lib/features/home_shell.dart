import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/app_install.dart';
import '../core/responsive.dart';
import '../core/settings.dart';
import '../core/theme.dart';
import '../data/providers.dart';
import 'addons/addons_screen.dart';
import 'addons/ai/ai_paywall.dart';
import 'addons/ai/plan_contract.dart';
import 'addons/ai/web_purchase_return.dart';
import 'addons/google_calendar/google_calendar_auto_sync.dart';
import 'addons/routine/routine_addon.dart';
import 'addons/store/store_links.dart';
import 'calendar/calendar_screen.dart';
import 'calendar/day_timeline_screen.dart';
import 'home_tabs.dart';
import 'notifications/notification_scheduler.dart';
import 'settings/settings_screen.dart';
import 'todo/tasks_screen.dart';

export 'home_tabs.dart' show HomeTab, homeTabProvider;

/// タブと、その画面。並びと出すものは、設定の「タブの並び替え」で変えられる（[homeTabsProvider]）。
/// 隠した画面は設定から開き、上に「設定」に戻るボタンを出す。
class HomeShell extends ConsumerWidget {
  const HomeShell({super.key});

  /// いつも使える画面（アドオン以外）。
  static const _basePages = <String, Widget>{
    // ホーム（1日・1週間・1ヶ月）とカレンダーは広い画面を生かし、ほかは読みやすい幅にする
    HomeTab.home: ReadableWidth(maxWidth: 1400, child: DayTimelineScreen()),
    HomeTab.tasks: ReadableWidth(child: TasksScreen()),
    HomeTab.calendar: ReadableWidth(maxWidth: 960, child: CalendarScreen()),
    HomeTab.addons: ReadableWidth(child: AddonsScreen()),
    HomeTab.settings: ReadableWidth(child: SettingsScreen()),
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final neo = context.neo;
    final tabs = ref.watch(homeTabsProvider);
    final selected = ref.watch(homeTabProvider);
    final inboxCount = ref.watch(inboxProvider).length;

    final inTabs = tabs.shown.any((t) => t.id == selected);
    // 設定から開いた、タブに出していない画面
    final fromSettings =
        !inTabs && tabs.hidden.any((t) => t.id == selected && t.addon == null);
    // 開いていたアドオンのタブがなくなったときは、ホームに戻す
    final current = inTabs || fromSettings ? selected : HomeTab.home;
    // 隠した画面を開いているあいだは「設定」を選んだ見た目にする
    final highlighted = fromSettings ? HomeTab.settings : current;
    final banner = _bannerFor(context, ref);
    void select(String id) => ref.read(homeTabProvider.notifier).set(id);

    final wide = Responsive.isWide(context);
    final pages = GoogleCalendarAutoSync(
      child: RoutineAutoExtend(
        child: NotificationScheduler(
          child: StoreLinkHandler(
            child: WebPurchaseReturn(
              child: Column(
                children: [
                  ?banner,
                  if (fromSettings)
                    MediaQuery.removePadding(
                      context: context,
                      removeTop: banner != null,
                      child: _BackToSettings(
                        onTap: () => select(HomeTab.settings),
                      ),
                    ),
                  Expanded(
                    key: const ValueKey('tab-pages'),
                    child: Builder(
                      builder: (context) => MediaQuery.removePadding(
                        context: context,
                        removeTop: fromSettings || banner != null,
                        // 並びは [allHomeTabs] の順（表示の順とは別）。並び替えても各画面の状態は残る
                        child: IndexedStack(
                          index: allHomeTabs.indexWhere((t) => t.id == current),
                          children: [
                            for (final t in allHomeTabs)
                              if (t.addon case final addon?)
                                // アドオンの画面は、はじめてタブを開いたときに作る
                                // （AI の履歴の読み込みなどを遅らせる）
                                tabs.shown.contains(t)
                                    ? _LazyTab(
                                        active: current == t.id,
                                        child: ReadableWidth(
                                          child: addon.buildHome(context),
                                        ),
                                      )
                                    : const SizedBox.shrink()
                              else
                                _basePages[t.id]!,
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    final items = [
      for (final t in tabs.shown)
        _TabItem(
          key: ValueKey('tab-${t.id}'),
          icon: t.id == highlighted ? t.selectedIcon : t.icon,
          label: t.label,
          selected: t.id == highlighted,
          badge: t.id == HomeTab.tasks && inboxCount > 0,
          onTap: () => select(t.id),
        ),
    ];

    // 幅をまたいでも各画面の状態が消えないよう、画面の部分は同じキーで置く
    final scaffold = Scaffold(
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
                  // 横向きのスマホなど、高さが足りない画面ではスクロールできるようにする
                  child: ListView(
                    padding: const EdgeInsets.only(top: 12),
                    children: [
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
    // Android の「戻る」でも、設定に戻る
    return PopScope(
      canPop: !fromSettings,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) select(HomeTab.settings);
      },
      child: scaffold,
    );
  }
}

/// 画面のいちばん上に出すお知らせ（あれば1つだけ。大事なものから）。
Widget? _bannerFor(BuildContext context, WidgetRef ref) {
  // 有料プランの二重の契約・支払いの失敗
  final contract = ref.watch(contractNoticeProvider);
  final uid = ref.watch(currentUserProvider.select((u) => u.value?.uid));
  if (contract.notice case final notice? when contract.uid == uid) {
    return _TopBanner(
      key: const ValueKey('banner-contract'),
      icon: Icons.error_outline_rounded,
      text: notice.message,
      action: '確認する',
      onTap: () => openPaywall(context),
    );
  }
  // Web 版を Android のブラウザで開いている人：ホーム画面に追加すると、アプリのように使える
  final install = ref.watch(appInstallProvider);
  if (Theme.of(context).platform == TargetPlatform.android &&
      install.available &&
      !ref.watch(_installDismissedProvider)) {
    return _TopBanner(
      key: const ValueKey('banner-install'),
      icon: Icons.add_to_home_screen_rounded,
      text: 'ホーム画面に追加すると、アプリのように使えます',
      action: '追加する',
      onTap: () => installWebApp(context, install),
      onClose: () => ref.read(_installDismissedProvider.notifier).dismiss(),
    );
  }
  return null;
}

/// 「ホーム画面に追加」のお知らせを閉じたか（設定からはいつでも追加できる）。
class _InstallDismissed extends Notifier<bool> {
  static const _key = 'installBannerDismissed';

  @override
  bool build() => ref.watch(sharedPreferencesProvider)?.getBool(_key) ?? false;

  void dismiss() {
    state = true;
    ref.read(sharedPreferencesProvider)?.setBool(_key, true);
  }
}

final _installDismissedProvider = NotifierProvider<_InstallDismissed, bool>(
  _InstallDismissed.new,
);

class _TopBanner extends StatelessWidget {
  const _TopBanner({
    super.key,
    required this.icon,
    required this.text,
    required this.action,
    required this.onTap,
    this.onClose,
  });

  final IconData icon;
  final String text;
  final String action;
  final VoidCallback onTap;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    final neo = context.neo;
    return Material(
      color: neo.primarySoft,
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: EdgeInsets.fromLTRB(16, 4, onClose == null ? 8 : 0, 4),
          child: Row(
            children: [
              Icon(icon, size: 20, color: neo.primary),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  text,
                  style: TextStyle(color: neo.ink, fontSize: 13, height: 1.4),
                ),
              ),
              TextButton(onPressed: onTap, child: Text(action)),
              if (onClose != null)
                IconButton(
                  tooltip: '閉じる',
                  iconSize: 18,
                  color: neo.subtle,
                  onPressed: onClose,
                  icon: const Icon(Icons.close_rounded),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// タブに出していない画面の上に出す、設定に戻るボタン。
class _BackToSettings extends StatelessWidget {
  const _BackToSettings({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => SafeArea(
    bottom: false,
    child: Align(
      alignment: Alignment.centerLeft,
      child: TextButton.icon(
        key: const ValueKey('back-to-settings'),
        onPressed: onTap,
        icon: const Icon(Icons.chevron_left_rounded),
        label: const Text('設定'),
      ),
    ),
  );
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
          // 幅の狭いスマホや、大きな文字の設定でも1行に収める
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 3),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                label,
                maxLines: 1,
                style: TextStyle(
                  fontSize: 11,
                  color: color,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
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
