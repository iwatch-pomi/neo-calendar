import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme.dart';
import '../../../core/widgets.dart';
import '../../../data/providers.dart';
import '../addon.dart';
import '../addon_registry.dart';

/// ずらしの操作をホームのどこに出すか。
enum ShiftDisplay {
  /// 画面下の控えめな1行バー。
  bar('画面下のバー', '今日の画面の下に「遅れた？ +5分 / +15分 / +30分」を常に出します'),

  /// ＋ボタンの横に収納。
  fab('＋ボタンの横に収納', '普段は隠しておき、時計ボタンを押したときだけ出します');

  const ShiftDisplay(this.label, this.description);
  final String label;
  final String description;
}

/// 予定の自動調整：想定より時間がかかったときに、
/// ずらせる予定をまとめて後ろへずらす（ずらせない予定は避けて回り込む）。
class ShiftAddon extends CalendarAddon {
  const ShiftAddon();

  static const addonId = 'auto_shift';
  static const displayKey = 'display';

  @override
  String get id => addonId;
  @override
  String get name => '予定の自動調整';

  @override
  String get whereToUse => 'ホーム（今日）の画面の下に、遅れたときに予定をずらすボタンが出ます';
  @override
  String get tagline => '遅れたら、ずらせる予定をまとめて後ろへ';
  @override
  String get description =>
      '作業が延びたら、ボタン一つで今以降のずらせる予定をまとめて後ろへずらします。'
      'ずらせない予定（会議・授業・培養の作業など）は動かさず、その後ろの空き時間へ回り込みます。';
  @override
  IconData get icon => Icons.more_time_rounded;
  @override
  Color get color => NeoColors.light.primary;
  @override
  List<AddonPreview> get previews => const [
    AddonPreview(
      'assets/addon_previews/auto_shift_1.webp',
      '遅れたら、画面の下の「+15分」などを押すだけ',
    ),
    AddonPreview(
      'assets/addon_previews/auto_shift_2.webp',
      'ずらせる予定がまとめて後ろへ。ずらせない予定はそのまま。元に戻すこともできます',
    ),
  ];

  /// アプリの中心機能なので、最初から有効にしておく。
  @override
  bool get defaultEnabled => true;

  @override
  Widget buildHome(BuildContext context) => const ShiftAddonScreen();
}

/// ホームに出すずらしの操作の形。アドオンが無効なら null。
final shiftDisplayProvider = Provider<ShiftDisplay?>((ref) {
  if (!ref.watch(addonIsEnabledProvider(ShiftAddon.addonId))) return null;
  final config =
      ref.watch(addonConfigProvider).value?[ShiftAddon.addonId] ?? const {};
  final name = config[ShiftAddon.displayKey];
  return ShiftDisplay.values.where((d) => d.name == name).firstOrNull ??
      ShiftDisplay.bar;
});

/// アドオンの設定画面：表示方法を選ぶ。
class ShiftAddonScreen extends ConsumerWidget {
  const ShiftAddonScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final neo = context.neo;
    final current = ref.watch(shiftDisplayProvider) ?? ShiftDisplay.bar;
    const addon = ShiftAddon();

    return Scaffold(
      appBar: AppBar(title: Text(addon.name)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        children: [
          Text(
            addon.description,
            style: TextStyle(color: neo.subtle, fontSize: 13, height: 1.6),
          ),
          const SectionLabel('ホームでの表示'),
          NeoCard(
            margin: EdgeInsets.zero,
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (final (i, d) in ShiftDisplay.values.indexed) ...[
                  if (i > 0) Divider(height: 1, indent: 16, color: neo.grid),
                  InkWell(
                    onTap: () => ref.read(repositoryProvider).setAddonConfig(
                      ShiftAddon.addonId,
                      {ShiftAddon.displayKey: d.name},
                    ),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  d.label,
                                  style: TextStyle(
                                    color: neo.ink,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  d.description,
                                  style: TextStyle(
                                    color: neo.subtle,
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (d == current)
                            Icon(Icons.check_rounded, color: neo.primary),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),
          Text(
            'ずらしの操作は、今日を表示しているときだけ出ます。',
            style: TextStyle(color: neo.subtle, fontSize: 12),
          ),
        ],
      ),
    );
  }
}
