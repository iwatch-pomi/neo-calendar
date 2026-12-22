import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme.dart';
import '../../../core/undo.dart';
import '../../../core/widgets.dart';
import '../../../data/providers.dart';
import '../addon.dart';
import '../store/store_entry.dart';
import '../store/store_pack_service.dart';
import 'app_icons.dart';
import 'app_theme.dart';

/// 着せかえ：カレンダーの色・デザイン・アプリのアイコンを変える。
class ThemeAddon extends CalendarAddon {
  const ThemeAddon();

  static const addonId = themeAddonId;

  @override
  String get id => addonId;
  @override
  String get name => '着せかえ';

  @override
  String get whereToUse => '「開く」で色やデザイン、アプリのアイコンを選べます';
  @override
  String get tagline => 'カラー・デザイン・アイコンを変える';
  @override
  String get description =>
      'カレンダーの色を「さくら」「オーシャン」などに着せかえます。'
      '角の丸みや、ずらせる予定を塗りで見せるか枠線で見せるかも選べます。'
      'iPhone では、ホーム画面のアプリのアイコンも変えられます。'
      '新しい着せかえは、アドオンストアから追加できます。';
  @override
  IconData get icon => Icons.palette_outlined;
  @override
  Color get color => const Color(0xFFD9577F);
  @override
  List<AddonPreview> get previews => const [
    AddonPreview(
      'assets/addon_previews/theme_1.webp',
      'カラーを選ぶだけで、アプリ全体の色が変わります',
    ),
    AddonPreview(
      'assets/addon_previews/theme_2.webp',
      '角の丸みや予定の見た目、アプリのアイコンも選べます',
    ),
  ];

  @override
  Widget buildHome(BuildContext context) => const ThemeHomeScreen();
}

/// 着せかえの設定を保存する。
Future<void> saveThemeConfig(WidgetRef ref, Map<String, Object?> config) =>
    ref.read(repositoryProvider).setAddonConfig(themeAddonId, config);

class ThemeHomeScreen extends ConsumerWidget {
  const ThemeHomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final neo = context.neo;
    final settings = ref.watch(themeSettingsProvider);
    final storeUrl = ref.watch(addonStoreUrlProvider);
    final iconSupported = ref.watch(appIconSupportedProvider).value ?? false;
    final currentIcon = ref.watch(currentAppIconProvider).value;

    return Scaffold(
      appBar: AppBar(
        title: const Text('着せかえ'),
        actions: [
          if (storeUrl.isNotEmpty)
            StoreButton(
              key: const ValueKey('theme-store'),
              url: '$storeUrl/#themes',
              label: 'ストアで探す',
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 40),
        children: [
          ThemeSample(colors: neo),
          SectionLabel('カラー', count: settings.all.length),
          Wrap(
            spacing: 10,
            runSpacing: 12,
            children: [
              for (final t in settings.all)
                _ThemeSwatch(
                  theme: t,
                  selected: t.id == settings.theme.id,
                  onTap: () => saveThemeConfig(ref, settings.select(t.id)),
                  onRemove: builtInThemes.any((b) => b.id == t.id)
                      ? null
                      : () => _confirmRemove(context, ref, settings, t),
                ),
            ],
          ),
          if (storeUrl.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.only(top: 8, bottom: 12),
              child: Text(
                '追加した着せかえは、長押しで消せます。',
                style: TextStyle(color: neo.subtle, fontSize: 12),
              ),
            ),
            StoreBanner(
              key: const ValueKey('theme-store-banner'),
              url: '$storeUrl/#themes',
              title: 'ほかの着せかえを探す',
              subtitle: 'アドオンストアで、色やアイコンを無料で追加できます',
            ),
          ],
          const SectionLabel('デザイン'),
          NeoCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _label(neo, '角の丸み'),
                SizedBox(
                  width: double.infinity,
                  child: SegmentedButton<CornerStyle>(
                    key: const ValueKey('theme-corner'),
                    showSelectedIcon: false,
                    segments: [
                      for (final c in CornerStyle.values)
                        ButtonSegment(value: c, label: Text(c.label)),
                    ],
                    selected: {settings.effectiveCorner},
                    onSelectionChanged: (v) => saveThemeConfig(
                      ref,
                      settings.withDesign(corner: v.single),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                _label(neo, 'ずらせる予定の見た目'),
                SizedBox(
                  width: double.infinity,
                  child: SegmentedButton<EventStyle>(
                    key: const ValueKey('theme-events'),
                    showSelectedIcon: false,
                    segments: [
                      for (final e in EventStyle.values)
                        ButtonSegment(value: e, label: Text(e.label)),
                    ],
                    selected: {settings.effectiveEvents},
                    onSelectionChanged: (v) => saveThemeConfig(
                      ref,
                      settings.withDesign(events: v.single),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  'カラーを選び直すと、その着せかえのおすすめのデザインに戻ります。',
                  style: TextStyle(color: neo.subtle, fontSize: 12),
                ),
              ],
            ),
          ),
          if (iconSupported) ...[
            const SectionLabel('アプリのアイコン'),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                for (final icon in appIcons)
                  AppIconTile(
                    icon: icon,
                    selected: icon.id == currentIcon?.id,
                    onTap: () => setAppIcon(ref, icon),
                  ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                'ホーム画面のアイコンが変わります（この端末だけ）。',
                style: TextStyle(color: neo.subtle, fontSize: 12),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _label(NeoColors neo, String text) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(
      text,
      style: TextStyle(
        color: neo.ink,
        fontWeight: FontWeight.w600,
        fontSize: 13,
      ),
    ),
  );

  Future<void> _confirmRemove(
    BuildContext context,
    WidgetRef ref,
    ThemeSettings settings,
    AppTheme theme,
  ) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('「${theme.name}」を消しますか？'),
        content: const Text('アドオンストアから、また追加できます。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('キャンセル'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('消す'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await saveThemeConfig(ref, settings.uninstall(theme.id));
      if (context.mounted) showMessage(context, '「${theme.name}」を消しました');
    }
  }
}

/// 着せかえの見本（予定とボタン）。[colors] の色とデザインで描く。
class ThemeSample extends StatelessWidget {
  const ThemeSample({super.key, required this.colors});
  final NeoColors colors;

  @override
  Widget build(BuildContext context) {
    final c = colors;
    Widget event(String title, String time, {required bool fixed}) {
      final border = fixed
          ? c.fixedBorder
          : c.outlineEvents
          ? c.primary.withValues(alpha: 0.6)
          : Colors.transparent;
      return Container(
        margin: const EdgeInsets.only(bottom: 6),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        decoration: BoxDecoration(
          color: c.blockFill(fixed),
          borderRadius: BorderRadius.circular(c.r(10)),
          border: Border.all(color: border),
        ),
        child: Row(
          children: [
            Icon(
              fixed
                  ? Icons.event_available_outlined
                  : Icons.radio_button_unchecked_rounded,
              size: 18,
              color: fixed ? c.subtle : c.primary,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                title,
                style: TextStyle(
                  color: c.ink,
                  fontWeight: FontWeight.w600,
                  fontSize: 13,
                ),
              ),
            ),
            Text(time, style: TextStyle(color: c.subtle, fontSize: 12)),
          ],
        ),
      );
    }

    return Container(
      key: const ValueKey('theme-sample'),
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
      decoration: BoxDecoration(
        color: c.timelineBg,
        borderRadius: BorderRadius.circular(c.r(16)),
        border: Border.all(color: c.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                '12月1日(火)',
                style: TextStyle(
                  color: c.ink,
                  fontWeight: FontWeight.w800,
                  fontSize: 16,
                ),
              ),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: c.primary,
                  borderRadius: BorderRadius.circular(c.r(20)),
                ),
                child: const Text(
                  '+15分',
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                    fontSize: 12,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          event('研究室ミーティング', '9:30', fixed: true),
          event('レポート作成', '10:45', fixed: false),
          event('PCR 実験', '13:20', fixed: false),
        ],
      ),
    );
  }
}

class _ThemeSwatch extends StatelessWidget {
  const _ThemeSwatch({
    required this.theme,
    required this.selected,
    required this.onTap,
    this.onRemove,
  });

  final AppTheme theme;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final neo = context.neo;
    return InkWell(
      key: ValueKey('theme-${theme.id}'),
      onTap: onTap,
      onLongPress: onRemove,
      borderRadius: BorderRadius.circular(14),
      child: SizedBox(
        width: 72,
        child: Column(
          children: [
            Container(
              width: 60,
              height: 60,
              decoration: BoxDecoration(
                color: theme.background,
                borderRadius: BorderRadius.circular(theme.corner.scale * 12),
                border: Border.all(
                  color: selected ? theme.primary : neo.line,
                  width: selected ? 2.5 : 1,
                ),
              ),
              alignment: Alignment.center,
              child: Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  color: theme.primary,
                  shape: BoxShape.circle,
                ),
                child: selected
                    ? const Icon(
                        Icons.check_rounded,
                        color: Colors.white,
                        size: 20,
                      )
                    : null,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              theme.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                color: neo.ink,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// アプリのアイコン 1つ。
class AppIconTile extends StatelessWidget {
  const AppIconTile({
    super.key,
    required this.icon,
    required this.selected,
    this.onTap,
    this.size = 58,
  });

  final AppIconOption icon;
  final bool selected;
  final VoidCallback? onTap;
  final double size;

  @override
  Widget build(BuildContext context) {
    final neo = context.neo;
    return InkWell(
      key: ValueKey('app-icon-${icon.id}'),
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: SizedBox(
        width: size + 14,
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.all(2.5),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(size * 0.25),
                border: Border.all(
                  color: selected ? neo.primary : Colors.transparent,
                  width: 2.5,
                ),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(size * 0.22),
                child: Container(
                  foregroundDecoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(size * 0.22),
                    border: Border.all(color: neo.line),
                  ),
                  child: Image.asset(icon.asset, width: size, height: size),
                ),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              icon.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                color: neo.ink,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
