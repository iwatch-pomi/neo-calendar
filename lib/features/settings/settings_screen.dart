import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/settings.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/providers.dart';

/// 設定：アカウント・週の開始曜日。
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final neo = context.neo;
    final settings = ref.watch(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);
    final demo = ref.watch(demoModeProvider);
    final user = ref.watch(currentUserProvider).value;

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(0, 0, 0, 24),
          children: [
            const PageHeader(title: '設定'),
            const SectionLabel(
              'アカウント',
              padding: EdgeInsets.fromLTRB(20, 24, 20, 8),
            ),
            _Group(
              children: [
                _Row(
                  icon: Icons.person_outline_rounded,
                  title: demo
                      ? 'デモモード'
                      : (user?.displayName ?? user?.email ?? 'サインイン中'),
                  subtitle: demo
                      ? '端末内のみに保存（同期なし）'
                      : (user?.email ?? 'クラウドに同期中'),
                ),
                if (!demo)
                  _Row(
                    icon: Icons.logout_rounded,
                    title: 'サインアウト',
                    onTap: () => ref.read(authServiceProvider).signOut(),
                  ),
              ],
            ),
            const SectionLabel(
              '表示',
              padding: EdgeInsets.fromLTRB(20, 24, 20, 8),
            ),
            _Group(
              children: [
                _Row(
                  icon: Icons.view_agenda_outlined,
                  title: 'ホームの表示',
                  trailing: PillSelector<HomeView>(
                    compact: true,
                    options: const [
                      (HomeView.list, 'リスト'),
                      (HomeView.timeline, 'タイムライン'),
                    ],
                    selected: settings.homeView,
                    onSelected: notifier.setHomeView,
                  ),
                ),
                _Row(
                  icon: Icons.date_range_outlined,
                  title: '週の開始曜日',
                  trailing: PillSelector<bool>(
                    compact: true,
                    options: const [(true, '月曜日'), (false, '日曜日')],
                    selected: settings.weekStartsOnMonday,
                    onSelected: notifier.setWeekStartsOnMonday,
                  ),
                ),
              ],
            ),
            const SectionLabel(
              'アプリについて',
              padding: EdgeInsets.fromLTRB(20, 24, 20, 8),
            ),
            _Group(
              children: [
                _Row(
                  icon: Icons.check_circle_outline_rounded,
                  title: 'NeoCalendar',
                  subtitle: '予定が崩れても、計画を立て直せる。',
                ),
              ],
            ),
            const SizedBox(height: 16),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Text(
                'ずらせない予定は白い枠、ずらせる予定は薄いグリーンで表示します。',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12, color: neo.subtle),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 行をまとめ、間を薄い線で区切る。
class _Group extends StatelessWidget {
  const _Group({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final neo = context.neo;
    // iOSの設定画面のように、カードの枠は付けず上下の細い線だけで区切る
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border.symmetric(horizontal: BorderSide(color: neo.line)),
      ),
      child: Column(
        children: [
          for (final (i, c) in children.indexed) ...[
            if (i > 0) Divider(height: 1, indent: 50, color: neo.grid),
            c,
          ],
        ],
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({
    required this.icon,
    required this.title,
    this.subtitle,
    this.trailing,
    this.onTap,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final neo = context.neo;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
        child: Row(
          children: [
            Icon(icon, size: 20, color: neo.subtle),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      color: neo.ink,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  if (subtitle != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      subtitle!,
                      style: TextStyle(fontSize: 12, color: neo.subtle),
                    ),
                  ],
                ],
              ),
            ),
            ?trailing,
            if (onTap != null && trailing == null)
              Icon(Icons.chevron_right_rounded, color: neo.subtle),
          ],
        ),
      ),
    );
  }
}
