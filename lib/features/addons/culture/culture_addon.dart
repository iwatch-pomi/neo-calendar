import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme.dart';
import '../../../core/time_utils.dart';
import '../../../core/undo.dart';
import '../../../data/change_set.dart';
import '../../../data/models.dart';
import '../../../data/providers.dart';
import '../../calendar/calendar_actions.dart';
import '../../scheduler/template_expander.dart';
import '../addon.dart';
import 'culture_protocol.dart';

/// 微生物の培養管理アドオン。
///
/// 培養を開始すると、プロトコルに沿った植え継ぎ・観察・回収の予定を
/// ずらせない予定として一括登録し、進行中の培養と「次の作業」を一覧できる。
class CultureAddon extends CalendarAddon {
  const CultureAddon();

  static const addonId = 'culture';

  @override
  String get id => addonId;
  @override
  String get name => '微生物実験の培養管理';
  @override
  String get tagline => '培養スケジュールを一括登録';
  @override
  String get description =>
      '菌種とプロトコルを選んで培養を開始すると、植え継ぎ・観察・回収の時刻を'
      '自動でカレンダーに登録。進行中の培養と次の作業をひと目で確認できます。';
  @override
  IconData get icon => Icons.biotech_rounded;
  static const colorValue = 0xFF12A594;

  @override
  Color get color => const Color(colorValue);

  @override
  Widget buildHome(BuildContext context) => const CultureHomeScreen();

  @override
  List<QuickAction> quickActions() => [
    QuickAction(
      label: '培養を開始',
      icon: icon,
      run: (context, ref, at) => startCulture(context, ref, at),
    ),
  ];
}

/// 培養を開始し、プロトコルの作業を予定として登録する。
Future<void> startCulture(
  BuildContext context,
  WidgetRef ref,
  DateTime initial,
) async {
  final input = await showModalBottomSheet<_StartInput>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    builder: (_) => _StartSheet(initial: initial),
  );
  if (input == null || !context.mounted) return;
  final actions = ref.read(calendarActionsProvider);
  final culture = Culture(
    id: actions.newId(),
    organism: input.organism,
    protocolId: input.protocol.id,
    startedAt: input.start,
  );
  final changes = ChangeSet(
    upsertBlocks: buildCultureBlocks(culture, input.protocol, actions.newId),
  );
  // 予定の登録を取り消しても培養の記録は残す（一覧から終了できる）。
  await ref.read(repositoryProvider).saveCulture(culture);
  if (!context.mounted) return;
  await applyWithUndo(
    context,
    ref,
    changes,
    '「${culture.organism}」の作業${changes.upsertBlocks.length}件を登録しました',
  );
}

/// 培養1件分の予定（すべてずらせない）を作る。
List<Block> buildCultureBlocks(
  Culture culture,
  CultureProtocol protocol,
  String Function() newId,
) => expandTemplate(
  protocol.steps,
  anchor: culture.startedAt,
  groupId: culture.groupId,
  newId: newId,
  addonId: CultureAddon.addonId,
  colorValue: CultureAddon.colorValue,
  titlePrefix: '${culture.organism}：',
);

class _StartInput {
  const _StartInput(this.organism, this.protocol, this.start);
  final String organism;
  final CultureProtocol protocol;
  final DateTime start;
}

class _StartSheet extends StatefulWidget {
  const _StartSheet({required this.initial});
  final DateTime initial;

  @override
  State<_StartSheet> createState() => _StartSheetState();
}

class _StartSheetState extends State<_StartSheet> {
  final _organism = TextEditingController();
  CultureProtocol _protocol = builtinProtocols.first;
  late DateTime _start = widget.initial;

  @override
  void dispose() {
    _organism.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final neo = context.neo;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        0,
        20,
        MediaQuery.viewInsetsOf(context).bottom + 20,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('培養を開始', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 12),
            TextField(
              controller: _organism,
              decoration: const InputDecoration(
                labelText: '菌種・株名',
                hintText: '例：E. coli BL21(DE3) pET-GFP',
              ),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<CultureProtocol>(
              initialValue: _protocol,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'プロトコル'),
              items: [
                for (final p in builtinProtocols)
                  DropdownMenuItem(value: p, child: Text(p.name)),
              ],
              onChanged: (p) => setState(() => _protocol = p ?? _protocol),
            ),
            const SizedBox(height: 4),
            Text(
              _protocol.description,
              style: TextStyle(fontSize: 12, color: neo.subtle),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              icon: const Icon(Icons.schedule_rounded),
              label: Text('開始：${formatDateTime(_start)}'),
              onPressed: () async {
                final d = await showDatePicker(
                  context: context,
                  initialDate: _start,
                  firstDate: DateTime(2020),
                  lastDate: DateTime(2100),
                );
                if (d == null || !context.mounted) return;
                final t = await showTimePicker(
                  context: context,
                  initialTime: TimeOfDay.fromDateTime(_start),
                );
                if (t == null) return;
                setState(
                  () => _start = DateTime(
                    d.year,
                    d.month,
                    d.day,
                    t.hour,
                    t.minute,
                  ),
                );
              },
            ),
            const SizedBox(height: 12),
            Text(
              '登録される作業（すべて ずらせない予定）',
              style: Theme.of(context).textTheme.labelLarge,
            ),
            const SizedBox(height: 4),
            for (final s in _protocol.steps)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(
                  children: [
                    Icon(Icons.lock_rounded, size: 14, color: neo.fixed),
                    const SizedBox(width: 6),
                    SizedBox(
                      width: 110,
                      child: Text(
                        formatDateTime(
                          _start.add(Duration(minutes: s.offsetMin)),
                        ),
                        style: const TextStyle(
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                    Expanded(child: Text(s.title)),
                  ],
                ),
              ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: () {
                final name = _organism.text.trim();
                Navigator.pop(
                  context,
                  _StartInput(name.isEmpty ? '培養' : name, _protocol, _start),
                );
              },
              child: Text('開始して${_protocol.steps.length}件を登録'),
            ),
          ],
        ),
      ),
    );
  }
}

class CultureHomeScreen extends ConsumerWidget {
  const CultureHomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final neo = context.neo;
    final cultures = [...?ref.watch(culturesProvider).value]
      ..sort((a, b) => b.startedAt.compareTo(a.startedAt));
    final active = cultures.where((c) => c.status == CultureStatus.active);
    final finished = cultures.where((c) => c.status == CultureStatus.finished);
    final now = ref.watch(clockProvider)();

    return Scaffold(
      appBar: AppBar(title: const Text('微生物実験の培養管理')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 100),
        children: [
          if (active.isEmpty)
            Padding(
              padding: const EdgeInsets.all(40),
              child: Text(
                '進行中の培養はありません',
                textAlign: TextAlign.center,
                style: TextStyle(color: neo.subtle),
              ),
            ),
          for (final c in active) _CultureCard(culture: c),
          if (finished.isNotEmpty)
            ExpansionTile(
              title: Text('終了した培養 ${finished.length}件'),
              children: [
                for (final c in finished)
                  ListTile(
                    title: Text(c.organism),
                    subtitle: Text(
                      '${protocolById(c.protocolId)?.name ?? c.protocolId} · '
                      '${formatDateTime(c.startedAt)} 開始',
                    ),
                  ),
              ],
            ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: null,
        onPressed: () => startCulture(context, ref, ceilTo(now, minutes: 15)),
        icon: const Icon(Icons.biotech_rounded),
        label: const Text('培養を開始'),
      ),
    );
  }
}

class _CultureCard extends ConsumerWidget {
  const _CultureCard({required this.culture});
  final Culture culture;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final neo = context.neo;
    final protocol = protocolById(culture.protocolId);
    final blocks =
        ref.watch(groupBlocksProvider(culture.groupId)).value ??
        const <Block>[];
    final now = ref.watch(nowTickerProvider).value ?? ref.read(clockProvider)();
    final done = blocks.where((b) => b.isDone || b.end.isBefore(now)).length;
    final next = blocks
        .where((b) => !b.isDone && b.end.isAfter(now))
        .firstOrNull;
    final elapsed = now.difference(culture.startedAt);

    return Card(
      margin: const EdgeInsets.symmetric(vertical: 6),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 8, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.biotech_rounded, color: neo.flexPalette[1]),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    culture.organism,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 16,
                    ),
                  ),
                ),
                Text(
                  elapsed.isNegative ? '開始前' : '経過 ${elapsed.inHours}時間',
                  style: TextStyle(color: neo.subtle, fontSize: 12),
                ),
                const SizedBox(width: 8),
              ],
            ),
            Padding(
              padding: const EdgeInsets.only(left: 32, top: 2),
              child: Text(
                protocol?.name ?? culture.protocolId,
                style: TextStyle(color: neo.subtle, fontSize: 12.5),
              ),
            ),
            const SizedBox(height: 10),
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: blocks.isEmpty ? 0 : done / blocks.length,
                  minHeight: 6,
                  color: neo.flexPalette[1],
                  backgroundColor: neo.grid,
                ),
              ),
            ),
            const SizedBox(height: 10),
            if (next != null)
              Container(
                margin: const EdgeInsets.only(right: 8),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: neo.fixedFill,
                  border: Border.all(color: neo.fixed, width: 1.5),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  children: [
                    Icon(Icons.lock_rounded, size: 16, color: neo.fixed),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '次：${next.title.split('：').last}\n'
                        '${formatDateTime(next.start)}',
                        style: const TextStyle(height: 1.35),
                      ),
                    ),
                  ],
                ),
              )
            else
              Text('すべての作業が終わりました', style: TextStyle(color: neo.subtle)),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: () => _finish(context, ref, blocks, now),
                  child: const Text('培養を終了'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _finish(
    BuildContext context,
    WidgetRef ref,
    List<Block> blocks,
    DateTime now,
  ) async {
    final future = blocks.where((b) => b.start.isAfter(now)).toList();
    final removeFuture = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('「${culture.organism}」を終了'),
        content: Text(
          future.isEmpty
              ? '培養を終了にします。'
              : 'この先の作業予定が${future.length}件あります。カレンダーから削除しますか？',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('キャンセル'),
          ),
          if (future.isNotEmpty)
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('予定は残す'),
            ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(future.isEmpty ? '終了' : '削除して終了'),
          ),
        ],
      ),
    );
    if (removeFuture == null || !context.mounted) return;
    await ref
        .read(repositoryProvider)
        .saveCulture(culture.copyWith(status: CultureStatus.finished));
    if (!context.mounted) return;
    if (removeFuture && future.isNotEmpty) {
      await applyWithUndo(
        context,
        ref,
        ChangeSet(deleteBlockIds: future.map((b) => b.id).toList()),
        'この先の作業${future.length}件を削除しました',
      );
    } else {
      showMessage(context, '培養を終了しました');
    }
  }
}
