import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/settings.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/providers.dart';

/// 設定：アカウント・テーマ・週の開始曜日。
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
      appBar: AppBar(title: const Text('設定')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 24),
        children: [
          const SectionTitle('アカウント'),
          NeoCard(
            child: Row(
              children: [
                IconBadge(
                  icon: Icons.person_rounded,
                  color: neo.primary,
                  size: 40,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        demo
                            ? 'デモモード'
                            : (user?.displayName ?? user?.email ?? 'サインイン中'),
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: neo.ink,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        demo ? '端末内のみに保存（同期なし）' : (user?.email ?? 'クラウドに同期中'),
                        style: TextStyle(fontSize: 12, color: neo.subtle),
                      ),
                    ],
                  ),
                ),
                if (!demo)
                  TextButton(
                    onPressed: () => ref.read(authServiceProvider).signOut(),
                    style: TextButton.styleFrom(foregroundColor: neo.fixed),
                    child: const Text('サインアウト'),
                  ),
              ],
            ),
          ),
          const SectionTitle('表示'),
          NeoCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                _SettingTile(
                  icon: Icons.palette_rounded,
                  title: 'テーマ',
                  child: SegmentedButton<ThemeMode>(
                    showSelectedIcon: false,
                    style: const ButtonStyle(
                      visualDensity: VisualDensity.compact,
                    ),
                    segments: const [
                      ButtonSegment(value: ThemeMode.light, label: Text('ライト')),
                      ButtonSegment(value: ThemeMode.dark, label: Text('ダーク')),
                      ButtonSegment(value: ThemeMode.system, label: Text('端末')),
                    ],
                    selected: {settings.themeMode},
                    onSelectionChanged: (s) => notifier.setThemeMode(s.first),
                  ),
                ),
                Divider(height: 1, indent: 64, color: neo.grid),
                _SettingTile(
                  icon: Icons.date_range_rounded,
                  title: '週の開始曜日',
                  child: SegmentedButton<bool>(
                    showSelectedIcon: false,
                    style: const ButtonStyle(
                      visualDensity: VisualDensity.compact,
                    ),
                    segments: const [
                      ButtonSegment(value: true, label: Text('月曜日')),
                      ButtonSegment(value: false, label: Text('日曜日')),
                    ],
                    selected: {settings.weekStartsOnMonday},
                    onSelectionChanged: (s) =>
                        notifier.setWeekStartsOnMonday(s.first),
                  ),
                ),
              ],
            ),
          ),
          const SectionTitle('アプリについて'),
          NeoCard(
            child: Row(
              children: [
                IconBadge(
                  icon: Icons.check_circle_rounded,
                  color: neo.primary,
                  size: 40,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'NeoCalendar',
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          color: neo.ink,
                        ),
                      ),
                      Text(
                        '予定が崩れても、計画を立て直せる。',
                        style: TextStyle(fontSize: 12, color: neo.subtle),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SettingTile extends StatelessWidget {
  const _SettingTile({
    required this.icon,
    required this.title,
    required this.child,
  });

  final IconData icon;
  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final neo = context.neo;
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              IconBadge(icon: icon, color: neo.primary, size: 36),
              const SizedBox(width: 14),
              Text(
                title,
                style: TextStyle(fontWeight: FontWeight.w700, color: neo.ink),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Padding(
            padding: const EdgeInsets.only(left: 50),
            child: SizedBox(width: double.infinity, child: child),
          ),
        ],
      ),
    );
  }
}
