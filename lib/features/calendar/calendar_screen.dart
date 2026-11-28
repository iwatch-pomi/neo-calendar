import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/settings.dart';
import '../../core/theme.dart';
import '../../core/time_utils.dart';
import '../../core/widgets.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../addons/addon_registry.dart';
import '../home_shell.dart';
import 'block_editor.dart';
import 'week_view.dart';
import 'widgets/block_tile.dart';

enum CalendarMode { month, week }

/// カレンダータブ：月表示（＋その日の予定一覧）と週表示を切り替える。
class CalendarScreen extends ConsumerStatefulWidget {
  const CalendarScreen({super.key});

  @override
  ConsumerState<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends ConsumerState<CalendarScreen> {
  CalendarMode _mode = CalendarMode.month;

  void _move(int direction) {
    final notifier = ref.read(selectedDayProvider.notifier);
    if (_mode == CalendarMode.month) {
      notifier.shiftMonth(direction);
    } else {
      notifier.shift(7 * direction);
    }
  }

  @override
  Widget build(BuildContext context) {
    final selected = ref.watch(selectedDayProvider);
    final neo = context.neo;
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            PageHeader(
              overline: 'カレンダー',
              title: formatMonth(selected),
              actions: [
                IconButton(
                  tooltip: '前へ',
                  icon: Icon(Icons.chevron_left_rounded, color: neo.subtle),
                  onPressed: () => _move(-1),
                ),
                IconButton(
                  tooltip: '次へ',
                  icon: Icon(Icons.chevron_right_rounded, color: neo.subtle),
                  onPressed: () => _move(1),
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
              child: PillSelector<CalendarMode>(
                options: const [
                  (CalendarMode.month, '月'),
                  (CalendarMode.week, '週'),
                ],
                selected: _mode,
                onSelected: (m) => setState(() => _mode = m),
              ),
            ),
            Expanded(
              child: _mode == CalendarMode.month
                  ? GestureDetector(
                      onHorizontalDragEnd: (d) {
                        final v = d.primaryVelocity ?? 0;
                        if (v.abs() > 200) _move(v < 0 ? 1 : -1);
                      },
                      child: const _MonthView(),
                    )
                  : const WeekView(),
            ),
          ],
        ),
      ),
    );
  }
}

class _MonthView extends ConsumerWidget {
  const _MonthView();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final neo = context.neo;
    final selected = ref.watch(selectedDayProvider);
    final firstWeekday = ref.watch(
      settingsProvider.select((s) => s.firstWeekday),
    );
    final now = ref.watch(nowTickerProvider).value ?? ref.read(clockProvider)();
    final firstOfMonth = DateTime(selected.year, selected.month);
    final gridStart = weekStart(firstOfMonth, firstWeekday: firstWeekday);
    final nextMonth = DateTime(selected.year, selected.month + 1);
    final daysShown = nextMonth.difference(gridStart).inDays;
    final rows = (daysShown / 7).ceil();
    final gridEnd = addDays(gridStart, rows * 7);
    final blocks =
        ref.watch(rangeBlocksProvider((gridStart, gridEnd))).value ??
        const <Block>[];
    final dayBlocks = blocks
        .where((b) => b.overlaps(selected, addDays(selected, 1)))
        .toList();

    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 24),
      children: [
        NeoCard(
          padding: const EdgeInsets.fromLTRB(8, 12, 8, 8),
          child: Column(
            children: [
              Row(
                children: [
                  for (var i = 0; i < 7; i++)
                    Expanded(
                      child: Center(
                        child: Text(
                          formatWeekday(addDays(gridStart, i)),
                          style: TextStyle(
                            fontSize: 11,
                            color: neo.subtle,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              for (var r = 0; r < rows; r++)
                Row(
                  children: [
                    for (var c = 0; c < 7; c++)
                      Expanded(
                        child: _MonthCell(
                          day: addDays(gridStart, r * 7 + c),
                          month: selected.month,
                          selected: selected,
                          now: now,
                          blocks: blocks,
                        ),
                      ),
                  ],
                ),
            ],
          ),
        ),
        SectionLabel(
          formatDay(selected),
          count: dayBlocks.length,
          trailing: TextButton(
            style: TextButton.styleFrom(
              foregroundColor: neo.subtle,
              visualDensity: VisualDensity.compact,
            ),
            onPressed: () =>
                ref.read(homeTabProvider.notifier).set(HomeTab.home),
            child: const Text('この日を開く ›'),
          ),
        ),
        if (dayBlocks.isEmpty)
          NeoCard(
            child: Text(
              '予定はありません',
              textAlign: TextAlign.center,
              style: TextStyle(color: neo.subtle),
            ),
          )
        else
          NeoCard(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Column(
              children: [for (final b in dayBlocks) _AgendaRow(block: b)],
            ),
          ),
      ],
    );
  }
}

class _MonthCell extends ConsumerWidget {
  const _MonthCell({
    required this.day,
    required this.month,
    required this.selected,
    required this.now,
    required this.blocks,
  });

  final DateTime day;
  final int month;
  final DateTime selected;
  final DateTime now;
  final List<Block> blocks;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final neo = context.neo;
    final isSelected = isSameDay(day, selected);
    final isToday = isSameDay(day, now);
    final inMonth = day.month == month;
    final mine = blocks.where((b) => b.overlaps(day, addDays(day, 1)));
    final hasFixed = mine.any((b) => b.isFixed);
    final hasFlex = mine.any((b) => b.isFlex);

    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () => ref.read(selectedDayProvider.notifier).set(day),
      child: SizedBox(
        height: 48,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 32,
              height: 32,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: isSelected ? neo.primary : Colors.transparent,
                shape: BoxShape.circle,
              ),
              child: Text(
                '${day.day}',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: isSelected || isToday
                      ? FontWeight.w800
                      : FontWeight.w500,
                  color: isSelected
                      ? Colors.white
                      : isToday
                      ? neo.primary
                      : inMonth
                      ? neo.ink
                      : neo.subtle.withValues(alpha: 0.5),
                ),
              ),
            ),
            const SizedBox(height: 2),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (hasFixed) _dot(neo.blockMark(true)),
                if (hasFlex) _dot(neo.blockMark(false)),
                if (!hasFixed && !hasFlex) _dot(Colors.transparent),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _dot(Color c) => Container(
    width: 4,
    height: 4,
    margin: const EdgeInsets.symmetric(horizontal: 1),
    decoration: BoxDecoration(color: c, shape: BoxShape.circle),
  );
}

class _AgendaRow extends StatelessWidget {
  const _AgendaRow({required this.block});
  final Block block;

  @override
  Widget build(BuildContext context) {
    final neo = context.neo;
    final b = block;
    final accent = neo.blockColor(b.isFixed);
    final icon = blockIcon(b, addonIcon: addonById(b.addonId)?.icon);
    return InkWell(
      onTap: () => showBlockEditor(context, block: b),
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        decoration: BoxDecoration(
          color: neo.blockFill(b.isFixed),
          borderRadius: BorderRadius.circular(6),
        ),
        child: Row(
          children: [
            SizedBox(
              width: 44,
              child: Text(
                hm(b.start),
                style: TextStyle(
                  color: neo.subtle,
                  fontSize: 13,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
            IconBadge(icon: icon, color: accent, size: 22),
            const SizedBox(width: 10),
            Expanded(
              child: Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: b.title,
                      style: TextStyle(
                        color: b.isFixed ? neo.fixed : neo.ink,
                        fontWeight: FontWeight.w600,
                        decoration: b.isDone
                            ? TextDecoration.lineThrough
                            : null,
                      ),
                    ),
                    if (b.isFixed)
                      TextSpan(
                        text: '（固定）',
                        style: TextStyle(color: neo.fixed, fontSize: 12),
                      ),
                  ],
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            Text(
              formatDuration(b.duration),
              style: TextStyle(color: neo.subtle, fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }
}
