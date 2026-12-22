import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/responsive.dart';
import '../../core/settings.dart';
import '../../core/theme.dart';
import '../../core/time_utils.dart';
import '../../core/undo.dart';
import '../../core/widgets.dart';
import '../../data/change_set.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../addons/addon.dart';
import '../addons/addon_registry.dart';
import '../addons/ai/ai_home_card.dart';
import '../addons/ai/ai_models.dart';
import '../addons/google_calendar/google_all_day.dart';
import '../addons/google_calendar/google_calendar_controller.dart';
import '../addons/shift/shift_addon.dart';
import '../search/search_screen.dart';
import '../todo/schedule_todo_sheet.dart';
import 'block_editor.dart';
import 'calendar_actions.dart';
import 'shift_bar.dart';
import 'week_view.dart';
import 'widgets/day_agenda.dart';
import 'widgets/day_timeline.dart';
import 'widgets/month_grid.dart';
import 'widgets/week_strip.dart';

/// ホーム画面：週の帯＋1日の予定（リスト／タイムライン）＋ずらしの操作。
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
    final view = ref.watch(settingsProvider.select((s) => s.homeView));
    final shiftDisplay = isToday ? ref.watch(shiftDisplayProvider) : null;
    final dayNotifier = ref.read(selectedDayProvider.notifier);
    final addAt = isToday ? ceilTo(now) : morningOf(day);
    final span = ref.watch(settingsProvider.select((s) => s.homeSpan));
    final monthMode = span == HomeSpan.month;
    final weekMode = span == HomeSpan.week;
    // 1日の表示のときだけ出すもの（週の帯・終日・おすすめ・ずらしの操作）
    final dayMode = span == HomeSpan.day;
    final firstWeekday = ref.watch(
      settingsProvider.select((s) => s.firstWeekday),
    );
    final thisWeekStart = weekStart(day, firstWeekday: firstWeekday);
    final settings = ref.read(settingsProvider.notifier);
    final locked = ref.watch(blockLockedProvider);

    /// 前後の月へ（日はできるだけそのまま）。
    void shiftMonth(int delta) {
      final last = DateTime(day.year, day.month + delta + 1, 0).day;
      dayNotifier.set(
        DateTime(day.year, day.month + delta, day.day > last ? last : day.day),
      );
    }

    Future<void> pickDate() async {
      final picked = await showDatePicker(
        context: context,
        initialDate: day,
        firstDate: DateTime(2020),
        lastDate: DateTime(2100),
      );
      if (picked != null) dayNotifier.set(picked);
    }

    final Widget body;
    if (weekMode) {
      body = WeekView(
        onSwipe: (delta) => dayNotifier.shift(7 * delta),
        onTapDay: (d) {
          // 日付を押したら、その日の1日表示へ
          dayNotifier.set(d);
          settings.setHomeSpan(HomeSpan.day);
        },
        onTapBlock: (b) => showBlockEditor(context, block: b),
        onTapEmpty: (t) => _showAddMenu(context, ref, dateOnly(t), t),
      );
    } else if (monthMode) {
      body = _HomeMonth(
        day: day,
        now: now,
        onShift: shiftMonth,
        onTapDay: (d) {
          // 日付を押したら、その日の1日表示へ
          dayNotifier.set(d);
          settings.setHomeSpan(HomeSpan.day);
        },
      );
    } else if (blocksAsync.hasError) {
      body = Center(child: Text('読み込みに失敗しました\n${blocksAsync.error}'));
    } else if (view == HomeView.list) {
      body = DayAgenda(
        day: day,
        blocks: blocks,
        now: now,
        iconFor: (b) => addonById(b.addonId)?.icon,
        onTapBlock: (b) => showBlockEditor(context, block: b),
        onTapGap: (t) => _showAddMenu(context, ref, day, t),
      );
    } else {
      body = DayTimeline(
        day: day,
        blocks: blocks,
        now: now,
        iconFor: (b) => addonById(b.addonId)?.icon,
        onTapBlock: (b) => showBlockEditor(context, block: b),
        onTapEmpty: (t) => _showAddMenu(context, ref, day, t),
        canChange: (b) => !locked(b),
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
      );
    }

    final isThisMonth = day.year == now.year && day.month == now.month;
    final isThisWeek = isSameDay(
      thisWeekStart,
      weekStart(now, firstWeekday: firstWeekday),
    );
    final spanToggle = _SpanToggle(
      span: span,
      onChanged: (s) => settings.setHomeSpan(s),
    );

    return Scaffold(
      body: SafeArea(
        bottom: false,
        // 1日の表示は読みやすい幅に、1週間・1ヶ月の表示は画面いっぱいに使う
        child: ReadableWidth(
          maxWidth: dayMode ? 900 : 1400,
          child: Column(
            children: [
              if (weekMode)
                PageHeader(
                  overline: formatMonth(day),
                  onOverlineTap: pickDate,
                  // スマホの幅では「11/30〜12/6」と短く書く
                  title: formatWeekRange(
                    thisWeekStart,
                    short: !Responsive.isWide(context),
                  ),
                  titleTrailing: isThisWeek
                      ? null
                      : TextButton(
                          onPressed: dayNotifier.today,
                          style: TextButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                          ),
                          child: const Text('今週へ'),
                        ),
                  actions: [
                    spanToggle,
                    IconButton(
                      key: const ValueKey('home-week-prev'),
                      tooltip: '前の週',
                      visualDensity: VisualDensity.compact,
                      icon: Icon(Icons.chevron_left_rounded, color: neo.ink),
                      onPressed: () => dayNotifier.shift(-7),
                    ),
                    IconButton(
                      key: const ValueKey('home-week-next'),
                      tooltip: '次の週',
                      visualDensity: VisualDensity.compact,
                      icon: Icon(Icons.chevron_right_rounded, color: neo.ink),
                      onPressed: () => dayNotifier.shift(7),
                    ),
                  ],
                )
              else if (monthMode)
                PageHeader(
                  overline: '${day.year}年',
                  onOverlineTap: pickDate,
                  title: '${day.month}月',
                  titleTrailing: isThisMonth
                      ? null
                      : TextButton(
                          onPressed: dayNotifier.today,
                          style: TextButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                          ),
                          child: const Text('今月へ'),
                        ),
                  actions: [
                    spanToggle,
                    IconButton(
                      key: const ValueKey('home-month-prev'),
                      tooltip: '前の月',
                      visualDensity: VisualDensity.compact,
                      icon: Icon(Icons.chevron_left_rounded, color: neo.ink),
                      onPressed: () => shiftMonth(-1),
                    ),
                    IconButton(
                      key: const ValueKey('home-month-next'),
                      tooltip: '次の月',
                      visualDensity: VisualDensity.compact,
                      icon: Icon(Icons.chevron_right_rounded, color: neo.ink),
                      onPressed: () => shiftMonth(1),
                    ),
                  ],
                )
              else
                PageHeader(
                  overline: formatMonth(day),
                  onOverlineTap: pickDate,
                  title: formatDay(day),
                  titleTrailing: isToday
                      ? null
                      : TextButton(
                          onPressed: dayNotifier.today,
                          style: TextButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                          ),
                          child: const Text('今日へ'),
                        ),
                  actions: [
                    spanToggle,
                    IconButton(
                      tooltip: '検索',
                      visualDensity: VisualDensity.compact,
                      icon: Icon(Icons.search_rounded, color: neo.ink),
                      onPressed: () => openSearch(context),
                    ),
                    IconButton(
                      key: const ValueKey('home-view-toggle'),
                      tooltip: view == HomeView.list ? 'タイムライン表示' : 'リスト表示',
                      visualDensity: VisualDensity.compact,
                      icon: Icon(
                        view == HomeView.list
                            ? Icons.view_timeline_outlined
                            : Icons.view_agenda_outlined,
                        color: neo.ink,
                      ),
                      onPressed: () => ref
                          .read(settingsProvider.notifier)
                          .setHomeView(
                            view == HomeView.list
                                ? HomeView.timeline
                                : HomeView.list,
                          ),
                    ),
                  ],
                ),
              if (dayMode) ...[
                const WeekStrip(),
                const SizedBox(height: 6),
                // アドオン「Googleカレンダー連携」：終日の予定
                AllDayStrip(day: day),
                _InboxNudge(day: day, blocks: blocks, now: now),
                // アドオン「AIアシスタント」：おすすめと「AIで更新」
                if (ref.watch(addonIsEnabledProvider(aiAddonId)))
                  AiHomeCard(day: day, blocks: blocks, now: now),
              ],
              Expanded(child: body),
            ],
          ),
        ),
      ),
      // ずらしの操作（アドオン「予定の自動調整」）。今日を表示中だけ出す
      bottomNavigationBar: dayMode && shiftDisplay == ShiftDisplay.bar
          ? ShiftBar(blocks: blocks)
          : null,
      floatingActionButton: _Fabs(
        showShift: dayMode && shiftDisplay == ShiftDisplay.fab,
        shiftEnabled: pendingFlexCount(blocks, now) > 0,
        onAdd: () => _showAddMenu(context, ref, day, addAt),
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

/// ＋ボタン。ずらしを「収納」にしているときは、その横に時計ボタンを置く。
class _Fabs extends StatefulWidget {
  const _Fabs({
    required this.showShift,
    required this.shiftEnabled,
    required this.onAdd,
  });

  final bool showShift;
  final bool shiftEnabled;
  final VoidCallback onAdd;

  @override
  State<_Fabs> createState() => _FabsState();
}

class _FabsState extends State<_Fabs> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final neo = context.neo;
    final add = FloatingActionButton(
      heroTag: null,
      tooltip: '追加',
      onPressed: widget.onAdd,
      child: const Icon(Icons.add_rounded),
    );
    if (!widget.showShift) return add;
    // 開いたときは「+5分 / +15分 / +30分 / 指定」をボタンの上に出す
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        if (_open) ...[
          Container(
            padding: const EdgeInsets.fromLTRB(4, 6, 8, 6),
            decoration: BoxDecoration(
              color: neo.card,
              borderRadius: BorderRadius.circular(28),
              border: neo.outline,
            ),
            child: ShiftChips(
              enabled: widget.shiftEnabled,
              onDone: () {
                if (mounted) setState(() => _open = false);
              },
            ),
          ),
          const SizedBox(height: 10),
        ],
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            FloatingActionButton.small(
              key: const ValueKey('shift-fab'),
              heroTag: null,
              tooltip: '遅れた？ まとめて後ろへ',
              backgroundColor: _open ? neo.primary : neo.card,
              foregroundColor: _open ? Colors.white : neo.primary,
              shape: CircleBorder(side: BorderSide(color: neo.line)),
              onPressed: () => setState(() => _open = !_open),
              child: Icon(
                _open ? Icons.close_rounded : Icons.more_time_rounded,
              ),
            ),
            const SizedBox(width: 10),
            add,
          ],
        ),
      ],
    );
  }
}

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
    final free = CalendarActions.freeTime(blocks, day, now);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
      child: Material(
        color: neo.primarySoft,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 2, 4, 2),
          child: Row(
            children: [
              Icon(Icons.checklist_rounded, size: 18, color: neo.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '未配置 ${inbox.length}件・空き ${formatDuration(free)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12.5, color: neo.ink),
                ),
              ),
              TextButton(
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
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  textStyle: const TextStyle(fontWeight: FontWeight.w600),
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

/// ホームの「日｜週｜月」の切り替え。
class _SpanToggle extends StatelessWidget {
  const _SpanToggle({required this.span, required this.onChanged});
  final HomeSpan span;
  final ValueChanged<HomeSpan> onChanged;

  @override
  Widget build(BuildContext context) {
    final neo = context.neo;
    return Padding(
      padding: const EdgeInsets.only(top: 6, right: 2),
      child: Container(
        padding: const EdgeInsets.all(2),
        decoration: BoxDecoration(
          color: neo.card,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: neo.line),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final s in HomeSpan.values)
              Material(
                color: s == span ? neo.primary : Colors.transparent,
                shape: const StadiumBorder(),
                child: InkWell(
                  key: ValueKey('home-span-${s.name}'),
                  customBorder: const StadiumBorder(),
                  onTap: () => onChanged(s),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 11,
                      vertical: 5,
                    ),
                    child: Text(
                      s.label,
                      semanticsLabel: s.spokenLabel,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: s == span ? Colors.white : neo.subtle,
                      ),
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

/// ホームの1ヶ月の表示。日をまたぐ予定と終日の予定は、つながった帯で出す。
class _HomeMonth extends ConsumerWidget {
  const _HomeMonth({
    required this.day,
    required this.now,
    required this.onShift,
    required this.onTapDay,
  });

  final DateTime day;
  final DateTime now;
  final ValueChanged<int> onShift;
  final ValueChanged<DateTime> onTapDay;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final firstWeekday = ref.watch(
      settingsProvider.select((s) => s.firstWeekday),
    );
    final (gridStart, rows) = MonthGrid.gridOf(day, firstWeekday);
    final gridEnd = addDays(gridStart, rows * 7);
    final blocks =
        ref.watch(rangeBlocksProvider((gridStart, gridEnd))).value ??
        const <Block>[];
    final allDay = ref.watch(googleAllDayEventsProvider);
    final items = [
      for (final e in allDay)
        if (e.end.isAfter(gridStart) && e.start.isBefore(gridEnd))
          MonthItem.allDay(e),
      for (final b in blocks) MonthItem.block(b),
    ];
    return GestureDetector(
      // 左右にスワイプして前後の月へ
      onHorizontalDragEnd: (d) {
        final v = d.primaryVelocity ?? 0;
        if (v.abs() < 300) return;
        onShift(v < 0 ? 1 : -1);
      },
      child: Padding(
        padding: const EdgeInsets.fromLTRB(4, 0, 4, 4),
        child: MonthGrid(
          key: const ValueKey('home-month'),
          month: day,
          firstWeekday: firstWeekday,
          items: items,
          now: now,
          selected: day,
          onTapDay: onTapDay,
          onTapItem: (item) {
            final b = item.block;
            if (b != null) {
              showBlockEditor(context, block: b);
            } else if (item.allDay != null) {
              showAllDayDetail(context, item.allDay!);
            }
          },
        ),
      ),
    );
  }
}
