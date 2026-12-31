import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme.dart';
import '../../../core/time_utils.dart';
import '../../../core/undo.dart';
import '../../../data/models.dart';
import '../../../data/providers.dart';
import '../../calendar/calendar_actions.dart';
import '../addon.dart';
import '../store/store_entry.dart';
import '../store/store_pack_service.dart';
import 'plan_pack_editor.dart';

/// 予定パック：複数の予定を事前にまとめておき、ボタン一つで
/// **分割されたまま** カレンダーに一括登録するアドオン。
class PlanPackAddon extends CalendarAddon {
  const PlanPackAddon();

  static const addonId = 'plan_pack';

  @override
  String get id => addonId;
  @override
  String get name => '複数予定の一括登録';

  @override
  String get tabLabel => '予定パック';
  @override
  String get whereToUse => 'ホームの＋の「予定パックを登録」から、まとめて予定を入れられます';
  @override
  String get tagline => '実験準備などの複数の予定をまとめて登録';
  @override
  String get description =>
      '「実験の日」「出張準備」など、いくつもの予定をセットで保存。'
      'ボタン一つで、1つ1つ分かれた予定としてまとめて登録できます。';
  @override
  IconData get icon => Icons.dashboard_customize_rounded;
  @override
  Color get color => NeoColors.light.primary;
  @override
  List<AddonPreview> get previews => const [
    AddonPreview(
      'assets/addon_previews/plan_pack_1.webp',
      '実験の手順など、いつも一緒に入れる予定をパックにしておけます',
    ),
    AddonPreview(
      'assets/addon_previews/plan_pack_2.webp',
      '開始の日時を選ぶだけで、まとめてカレンダーに登録',
    ),
  ];

  @override
  Widget buildHome(BuildContext context) => const PlanPackHomeScreen();

  @override
  List<QuickAction> quickActions() => [
    QuickAction(
      label: '予定パックを登録',
      icon: icon,
      run: (context, ref, at) async {
        final packs = ref.read(planPacksProvider).value ?? const <PlanPack>[];
        if (packs.isEmpty) {
          showMessage(context, '予定パックがありません。アドオン画面から作成してください');
          return;
        }
        final pack = await showModalBottomSheet<PlanPack>(
          context: context,
          showDragHandle: true,
          builder: (context) => SafeArea(
            child: ListView(
              shrinkWrap: true,
              children: [
                for (final p in packs)
                  ListTile(
                    leading: Icon(icon),
                    title: Text(p.name),
                    subtitle: Text(
                      '${p.items.length}件 · ${formatDuration(p.span)}',
                    ),
                    onTap: () => Navigator.pop(context, p),
                  ),
              ],
            ),
          ),
        );
        if (pack == null || !context.mounted) return;
        await confirmAndApplyPack(context, ref, pack, at);
      },
    ),
  ];
}

/// 開始時刻を確認してから、パックをブロック群として登録する。
Future<void> confirmAndApplyPack(
  BuildContext context,
  WidgetRef ref,
  PlanPack pack,
  DateTime initial,
) async {
  final anchor = await showModalBottomSheet<DateTime>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _ApplySheet(pack: pack, initial: initial),
  );
  if (anchor == null || !context.mounted) return;
  final actions = ref.read(calendarActionsProvider);
  final changes = actions.applyTemplate(
    pack.items,
    anchor: anchor,
    groupId: 'pack:${actions.newId()}',
    addonId: PlanPackAddon.addonId,
  );
  await applyWithUndo(
    context,
    ref,
    changes,
    '「${pack.name}」の${pack.items.length}件を登録しました',
  );
}

class PlanPackHomeScreen extends ConsumerWidget {
  const PlanPackHomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final neo = context.neo;
    final packs = ref.watch(planPacksProvider).value ?? const <PlanPack>[];
    final now = ref.watch(clockProvider)();
    final storeUrl = ref.watch(addonStoreUrlProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('複数予定の一括登録'),
        actions: [
          if (storeUrl.isNotEmpty)
            StoreButton(
              key: const ValueKey('plan-pack-store'),
              url: '$storeUrl/#packs',
              label: 'ストアで探す',
            ),
        ],
      ),
      body: packs.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('まだ予定パックがありません', style: TextStyle(color: neo.subtle)),
                    if (storeUrl.isNotEmpty) ...[
                      const SizedBox(height: 16),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 480),
                        child: packStoreBanner(storeUrl),
                      ),
                    ],
                  ],
                ),
              ),
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 100),
              children: [
                for (final p in packs)
                  Card(
                    margin: const EdgeInsets.symmetric(vertical: 6),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 14, 8, 8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  p.name,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 16,
                                  ),
                                ),
                              ),
                              Text(
                                '${p.items.length}件 · ${formatDuration(p.span)}',
                                style: TextStyle(
                                  color: neo.subtle,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: PackPreview(items: p.items),
                          ),
                          const SizedBox(height: 6),
                          Row(
                            children: [
                              TextButton(
                                onPressed: () => Navigator.of(context).push(
                                  MaterialPageRoute<void>(
                                    builder: (_) => PlanPackEditor(pack: p),
                                  ),
                                ),
                                child: const Text('編集'),
                              ),
                              TextButton(
                                onPressed: () => ref
                                    .read(repositoryProvider)
                                    .deletePlanPack(p.id),
                                style: TextButton.styleFrom(
                                  foregroundColor: neo.fixed,
                                ),
                                child: const Text('削除'),
                              ),
                              const Spacer(),
                              FilledButton.icon(
                                onPressed: () => confirmAndApplyPack(
                                  context,
                                  ref,
                                  p,
                                  ceilTo(now, minutes: 15),
                                ),
                                icon: const Icon(Icons.playlist_add_rounded),
                                label: const Text('カレンダーに登録'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                if (storeUrl.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: packStoreBanner(storeUrl),
                  ),
              ],
            ),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: null,
        onPressed: () => Navigator.of(
          context,
        ).push(MaterialPageRoute<void>(builder: (_) => const PlanPackEditor())),
        icon: const Icon(Icons.add_rounded),
        label: const Text('パックを作る'),
      ),
    );
  }
}

/// パックの中身を横長の帯で見せるプレビュー。
class PackPreview extends StatelessWidget {
  const PackPreview({super.key, required this.items});
  final List<TemplateItem> items;

  @override
  Widget build(BuildContext context) {
    final neo = context.neo;
    if (items.isEmpty) return const SizedBox(height: 28);
    final first = items.map((i) => i.offsetMin).reduce((a, b) => a < b ? a : b);
    final last = items
        .map((i) => i.offsetMin + i.durationMin)
        .reduce((a, b) => a > b ? a : b);
    final span = (last - first).clamp(1, 1 << 30);
    return SizedBox(
      height: 28,
      child: LayoutBuilder(
        builder: (context, c) => Stack(
          children: [
            Positioned.fill(
              child: Container(
                decoration: BoxDecoration(
                  color: neo.grid.withValues(alpha: 0.5),
                  borderRadius: BorderRadius.circular(6),
                ),
              ),
            ),
            for (final item in items)
              Positioned(
                left: (item.offsetMin - first) / span * c.maxWidth,
                width: (item.durationMin / span * c.maxWidth).clamp(
                  3,
                  c.maxWidth,
                ),
                top: 0,
                bottom: 0,
                child: Tooltip(
                  message: item.title,
                  child: Container(
                    margin: const EdgeInsets.symmetric(horizontal: 1),
                    decoration: BoxDecoration(
                      color: neo.blockFill(item.kind == BlockKind.fixed),
                      border: Border.all(
                        color: item.kind == BlockKind.fixed
                            ? neo.fixedBorder
                            : Colors.transparent,
                      ),
                      borderRadius: BorderRadius.circular(5),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _ApplySheet extends StatefulWidget {
  const _ApplySheet({required this.pack, required this.initial});
  final PlanPack pack;
  final DateTime initial;

  @override
  State<_ApplySheet> createState() => _ApplySheetState();
}

class _ApplySheetState extends State<_ApplySheet> {
  late DateTime _anchor = widget.initial;

  @override
  Widget build(BuildContext context) {
    final neo = context.neo;
    final items = [...widget.pack.items]
      ..sort((a, b) => a.offsetMin.compareTo(b.offsetMin));
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '「${widget.pack.name}」を登録',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.event_rounded),
                  label: Text(formatDay(_anchor)),
                  onPressed: () async {
                    final d = await showDatePicker(
                      context: context,
                      initialDate: _anchor,
                      firstDate: DateTime(2020),
                      lastDate: DateTime(2100),
                    );
                    if (d != null && mounted) {
                      setState(
                        () => _anchor = DateTime(
                          d.year,
                          d.month,
                          d.day,
                          _anchor.hour,
                          _anchor.minute,
                        ),
                      );
                    }
                  },
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                icon: const Icon(Icons.schedule_rounded),
                label: Text('${hm(_anchor)} 開始'),
                onPressed: () async {
                  final t = await showTimePicker(
                    context: context,
                    initialTime: TimeOfDay.fromDateTime(_anchor),
                  );
                  if (t != null && mounted) {
                    setState(
                      () => _anchor = DateTime(
                        _anchor.year,
                        _anchor.month,
                        _anchor.day,
                        t.hour,
                        t.minute,
                      ),
                    );
                  }
                },
              ),
            ],
          ),
          const SizedBox(height: 12),
          ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(context).height * 0.4,
            ),
            child: ListView(
              shrinkWrap: true,
              children: [
                for (final i in items)
                  ListTile(
                    dense: true,
                    leading: Icon(
                      i.kind == BlockKind.fixed
                          ? Icons.lock_rounded
                          : Icons.waves_rounded,
                      color: i.kind == BlockKind.fixed ? neo.fixed : null,
                    ),
                    title: Text(i.title),
                    trailing: Text(
                      formatRange(
                        _anchor.add(Duration(minutes: i.offsetMin)),
                        _anchor.add(
                          Duration(minutes: i.offsetMin + i.durationMin),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: () => Navigator.pop(context, _anchor),
            child: Text('${items.length}件の予定として登録'),
          ),
        ],
      ),
    );
  }
}

/// 予定パックの画面に出す、ストアへの案内。
Widget packStoreBanner(String storeUrl) => StoreBanner(
  key: const ValueKey('plan-pack-store-banner'),
  url: '$storeUrl/#packs',
  title: 'ほかの予定パックを探す',
  subtitle: 'アドオンストアで、実験や授業の予定パックを無料で追加できます',
);
