import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme.dart';
import '../../core/time_utils.dart';
import '../../core/undo.dart';
import '../../core/widgets.dart';
import '../../data/change_set.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../addons/addon.dart';
import '../addons/addon_registry.dart';
import '../todo/schedule_todo_sheet.dart';
import 'block_editor.dart';
import 'calendar_actions.dart';
import 'shift_bar.dart';
import 'widgets/day_timeline.dart';
import 'widgets/week_strip.dart';

/// ホーム画面：1日のタイムライン＋ずらしバー。
class DayTimelineScreen extends ConsumerWidget {
  const DayTimelineScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final day = ref.watch(selectedDayProvider);
    final now = ref.watch(nowTickerProvider).value ?? ref.read(clockProvider)();
    final blocksAsync = ref.watch(dayBlocksProvider(day));
    final blocks = blocksAsync.value ?? const <Block>[];
    final isToday = isSameDay(day, now);
    final neo = context.neo;

    final dayNotifier = ref.read(selectedDayProvider.notifier);
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            PageHeader(
              overline: formatMonth(day),
              title: formatDay(day),
              titleTrailing: Material(
                color: isToday ? neo.primarySoft : Colors.transparent,
                shape: StadiumBorder(side: BorderSide(color: neo.line)),
                child: InkWell(
                  customBorder: const StadiumBorder(),
                  onTap: isToday ? null : dayNotifier.today,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 3,
                    ),
                    child: Text(
                      isToday ? '今日' : '今日へ',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: isToday ? neo.ink : neo.subtle,
                      ),
                    ),
                  ),
                ),
              ),
              actions: [
                IconButton(
                  tooltip: '日付を選ぶ',
                  icon: Icon(Icons.calendar_today_outlined, color: neo.subtle),
                  onPressed: () async {
                    final picked = await showDatePicker(
                      context: context,
                      initialDate: day,
                      firstDate: DateTime(2020),
                      lastDate: DateTime(2100),
                    );
                    if (picked != null) dayNotifier.set(picked);
                  },
                ),
              ],
            ),
            const WeekStrip(),
            const SizedBox(height: 4),
            _InboxNudge(day: day, blocks: blocks, now: now),
            Expanded(
              child: blocksAsync.hasError
                  ? Center(child: Text('読み込みに失敗しました\n${blocksAsync.error}'))
                  : DayTimeline(
                      day: day,
                      blocks: blocks,
                      now: now,
                      iconFor: (b) => addonById(b.addonId)?.icon,
                      onTapBlock: (b) => showBlockEditor(context, block: b),
                      onTapEmpty: (t) => _showAddMenu(context, ref, day, t),
                      onMove: (b, start) => applyWithUndo(
                        context,
                        ref,
                        ChangeSet(upsertBlocks: [b.movedTo(start)]),
                        '「${b.title}」を${hm(start)}に移動しました',
                      ),
                      onResize: (b, end) => applyWithUndo(
                        context,
                        ref,
                        ChangeSet(upsertBlocks: [b.copyWith(end: end)]),
                        '「${b.title}」を${formatRange(b.start, end)}にしました',
                      ),
                    ),
            ),
          ],
        ),
      ),
      // ずらしバーは画面下に固定し、＋ボタンはその上に浮かせる
      bottomNavigationBar: isToday ? ShiftBar(blocks: blocks) : null,
      floatingActionButton: FloatingActionButton(
        heroTag: null,
        tooltip: '追加',
        onPressed: () => _showAddMenu(
          context,
          ref,
          day,
          isToday ? ceilTo(now) : morningOf(day),
        ),
        child: const Icon(Icons.add_rounded),
      ),
    );
  }

  Future<void> _showAddMenu(
    BuildContext context,
    WidgetRef ref,
    DateTime day,
    DateTime at,
  ) async {
    final addons = ref.read(enabledAddonsProvider);
    final quick = [for (final a in addons) ...a.quickActions()];
    final choice = await showModalBottomSheet<Object>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                '${formatDay(at)} ${hm(at)}',
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            ListTile(
              leading: const Icon(Icons.event_rounded),
              title: const Text('新しい予定'),
              onTap: () => Navigator.pop(context, 'new'),
            ),
            ListTile(
              leading: const Icon(Icons.inbox_rounded),
              title: const Text('未配置のタスクを入れる'),
              subtitle: const Text('この時刻以降の空き時間に配置'),
              onTap: () => Navigator.pop(context, 'todo'),
            ),
            if (quick.isNotEmpty) const Divider(),
            for (final q in quick)
              ListTile(
                leading: Icon(q.icon),
                title: Text(q.label),
                onTap: () => Navigator.pop(context, q),
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (!context.mounted || choice == null) return;
    switch (choice) {
      case 'new':
        await showBlockEditor(context, initialStart: at);
      case 'todo':
        await pickAndScheduleTodo(context, ref, day: day, from: at);
      case final QuickAction q:
        await q.run(context, ref, at);
    }
  }
}

/// 「予定に入れないToDoは溜まるだけ」を見える化する帯。
class _InboxNudge extends ConsumerWidget {
  const _InboxNudge({
    required this.day,
    required this.blocks,
    required this.now,
  });

  final DateTime day;
  final List<Block> blocks;
  final DateTime now;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final inbox = ref.watch(inboxProvider);
    if (inbox.isEmpty || dateOnly(day).isBefore(dateOnly(now))) {
      return const SizedBox.shrink();
    }
    final neo = context.neo;
    final total = inbox.fold(Duration.zero, (sum, t) => sum + t.estimate);
    final free = CalendarActions.freeTime(blocks, day, now);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: neo.card,
          borderRadius: BorderRadius.circular(14),
          border: neo.outline,
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 8, 8, 8),
          child: Row(
            children: [
              IconBadge(
                icon: Icons.checklist_rounded,
                color: neo.ink,
                size: 28,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  '未配置 ${inbox.length}件（${formatDuration(total)}）\n'
                  '空き ${formatDuration(free)}',
                  style: TextStyle(
                    fontSize: 12.5,
                    height: 1.35,
                    color: neo.ink,
                  ),
                ),
              ),
              FilledButton(
                onPressed: free == Duration.zero
                    ? null
                    : () async {
                        final changes = await ref
                            .read(calendarActionsProvider)
                            .fillFreeTime(day, inbox);
                        if (!context.mounted) return;
                        if (changes.isEmpty) {
                          showMessage(context, '入る空き時間がありませんでした');
                          return;
                        }
                        await applyWithUndo(
                          context,
                          ref,
                          changes,
                          '${changes.upsertBlocks.length}件のToDoを空き時間に入れました',
                        );
                      },
                style: FilledButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                ),
                child: const Text('空きに入れる'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
