import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme.dart';
import '../../../core/time_utils.dart';
import '../../../data/models.dart';
import '../../addons/google_calendar/google_all_day.dart';

/// 1ヶ月の表に置く1件（予定、または Google の終日の予定）。
class MonthItem {
  MonthItem._({
    required this.id,
    required this.title,
    required this.firstDay,
    required this.lastDay,
    required this.bar,
    required this.order,
    this.block,
    this.allDay,
  });

  /// ラボカレの予定。日をまたぐものは帯にする。
  factory MonthItem.block(Block b) {
    final first = dateOnly(b.start);
    // 0時ちょうどに終わる予定は、前の日までとする
    final last = dateOnly(b.end.subtract(const Duration(microseconds: 1)));
    final lastDay = last.isBefore(first) ? first : last;
    return MonthItem._(
      id: b.id,
      title: b.title,
      firstDay: first,
      lastDay: lastDay,
      bar: lastDay != first,
      order: b.start,
      block: b,
    );
  }

  /// Google の終日の予定。1日だけでも帯にする。
  factory MonthItem.allDay(AllDayEvent e) => MonthItem._(
    id: 'allday-${e.calendarId}-${e.id}',
    title: e.title,
    firstDay: e.start,
    lastDay: addDays(e.end, -1).isBefore(e.start)
        ? e.start
        : addDays(e.end, -1),
    bar: true,
    order: e.start,
    allDay: e,
  );

  final String id;
  final String title;
  final DateTime firstDay;

  /// 最後の日（この日を含む）。
  final DateTime lastDay;

  /// 帯で描くか（日をまたぐ予定・終日の予定）。false なら1日の中の1行。
  final bool bar;

  /// 同じ日の中での並び（開始時刻）。
  final DateTime order;
  final Block? block;
  final AllDayEvent? allDay;
}

/// 週の中での1件の位置（何段目の、何曜日から何曜日まで）。
class MonthSlot {
  const MonthSlot(this.item, this.lane, this.from, this.to);
  final MonthItem item;
  final int lane;

  /// 週の中の列（0〜6）。
  final int from;
  final int to;

  /// 前の週から続いているか（左の角を丸めない）。
  bool continuesFromPrev(DateTime weekStart) =>
      item.firstDay.isBefore(weekStart);

  /// 次の週へ続くか（右の角を丸めない）。
  bool continuesToNext(DateTime weekStart) =>
      item.lastDay.isAfter(addDays(weekStart, 6));
}

/// 1週間ぶんの並べ方を決める。
///
/// 帯（日をまたぐ予定）を先に、長いものほど上の段に置き、つながった1本の線にする。
/// 1日の中の予定は、その日の空いている段に開始時刻の順で入れる。
List<MonthSlot> layoutMonthWeek(DateTime weekStart, List<MonthItem> items) {
  final weekEnd = addDays(weekStart, 6);
  int col(DateTime d) => d.difference(weekStart).inHours ~/ 24;
  final inWeek = [
    for (final i in items)
      if (!i.lastDay.isBefore(weekStart) && !i.firstDay.isAfter(weekEnd)) i,
  ];
  final bars = inWeek.where((i) => i.bar).toList()
    ..sort((a, b) {
      final s = a.firstDay.compareTo(b.firstDay);
      if (s != 0) return s;
      final len = b.lastDay.compareTo(a.lastDay);
      if (len != 0) return len;
      return a.order.compareTo(b.order);
    });
  final singles = inWeek.where((i) => !i.bar).toList()
    ..sort((a, b) => a.order.compareTo(b.order));

  // 曜日ごとに、使っている段
  final used = List.generate(7, (_) => <int>{});
  final slots = <MonthSlot>[];
  for (final b in bars) {
    final from = b.firstDay.isBefore(weekStart) ? 0 : col(b.firstDay);
    final to = b.lastDay.isAfter(weekEnd) ? 6 : col(b.lastDay);
    var lane = 0;
    while (true) {
      var free = true;
      for (var c = from; c <= to; c++) {
        if (used[c].contains(lane)) {
          free = false;
          break;
        }
      }
      if (free) break;
      lane++;
    }
    for (var c = from; c <= to; c++) {
      used[c].add(lane);
    }
    slots.add(MonthSlot(b, lane, from, to));
  }
  for (final s in singles) {
    final c = col(s.firstDay);
    var lane = 0;
    while (used[c].contains(lane)) {
      lane++;
    }
    used[c].add(lane);
    slots.add(MonthSlot(s, lane, c, c));
  }
  return slots;
}

/// Googleカレンダーのような1ヶ月の表。日をまたぐ予定は、日付をまたいだ1本の帯で描く。
class MonthGrid extends StatelessWidget {
  const MonthGrid({
    super.key,
    required this.month,
    required this.firstWeekday,
    required this.items,
    required this.now,
    required this.selected,
    required this.onTapDay,
    required this.onTapItem,
  });

  /// 表示する月（その月のどの日でもよい）。
  final DateTime month;
  final int firstWeekday;
  final List<MonthItem> items;
  final DateTime now;
  final DateTime selected;
  final ValueChanged<DateTime> onTapDay;
  final ValueChanged<MonthItem> onTapItem;

  /// 表に並ぶ最初の日と、週の数。
  static (DateTime, int) gridOf(DateTime month, int firstWeekday) {
    final first = DateTime(month.year, month.month);
    final start = weekStart(first, firstWeekday: firstWeekday);
    final next = DateTime(month.year, month.month + 1);
    final rows = (next.difference(start).inHours / 24 / 7).ceil();
    return (start, rows);
  }

  static const _weekdayHeight = 24.0;
  static const _dateHeight = 24.0;
  static const _minRowHeight = 72.0;

  @override
  Widget build(BuildContext context) {
    final neo = context.neo;
    final (gridStart, rows) = gridOf(month, firstWeekday);
    return LayoutBuilder(
      builder: (context, c) {
        final wide = c.maxWidth >= 600;
        final laneHeight = wide ? 20.0 : 17.0;
        final available = c.maxHeight.isFinite
            ? c.maxHeight - _weekdayHeight
            : rows * 96.0;
        final rowHeight = available / rows < _minRowHeight
            ? _minRowHeight
            : available / rows;
        final grid = Column(
          children: [
            SizedBox(
              height: _weekdayHeight,
              child: Row(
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
            ),
            for (var r = 0; r < rows; r++)
              SizedBox(
                height: rowHeight,
                child: _WeekRow(
                  weekStart: addDays(gridStart, r * 7),
                  month: DateTime(month.year, month.month).month,
                  items: items,
                  now: now,
                  selected: selected,
                  laneHeight: laneHeight,
                  dateHeight: _dateHeight,
                  showTime: wide,
                  onTapDay: onTapDay,
                  onTapItem: onTapItem,
                ),
              ),
          ],
        );
        if (rowHeight * rows + _weekdayHeight <= c.maxHeight + 0.5) {
          return grid;
        }
        return SingleChildScrollView(child: grid);
      },
    );
  }
}

class _WeekRow extends StatelessWidget {
  const _WeekRow({
    required this.weekStart,
    required this.month,
    required this.items,
    required this.now,
    required this.selected,
    required this.laneHeight,
    required this.dateHeight,
    required this.showTime,
    required this.onTapDay,
    required this.onTapItem,
  });

  final DateTime weekStart;
  final int month;
  final List<MonthItem> items;
  final DateTime now;
  final DateTime selected;
  final double laneHeight;
  final double dateHeight;
  final bool showTime;
  final ValueChanged<DateTime> onTapDay;
  final ValueChanged<MonthItem> onTapItem;

  @override
  Widget build(BuildContext context) {
    final neo = context.neo;
    return LayoutBuilder(
      builder: (context, c) {
        final cellWidth = c.maxWidth / 7;
        final slots = layoutMonthWeek(weekStart, items);
        final maxLanes = ((c.maxHeight - dateHeight - 2) / laneHeight)
            .floor()
            .clamp(0, 99);
        final perDay = List.filled(7, 0);
        for (final s in slots) {
          for (var d = s.from; d <= s.to; d++) {
            perDay[d]++;
          }
        }
        // 入りきらない日があれば、最後の段を「+n」に使う
        final overflow = perDay.any((n) => n > maxLanes);
        final lanes = overflow ? (maxLanes - 1).clamp(0, 99) : maxLanes;
        final hidden = List.filled(7, 0);
        for (final s in slots) {
          if (s.lane < lanes) continue;
          for (var d = s.from; d <= s.to; d++) {
            hidden[d]++;
          }
        }

        return Stack(
          children: [
            // 日付のマス（タップでその日へ）
            Row(
              children: [
                for (var d = 0; d < 7; d++)
                  Expanded(
                    child: _DayCell(
                      day: addDays(weekStart, d),
                      inMonth: addDays(weekStart, d).month == month,
                      isToday: isSameDay(addDays(weekStart, d), now),
                      isSelected: isSameDay(addDays(weekStart, d), selected),
                      dateHeight: dateHeight,
                      onTap: () => onTapDay(addDays(weekStart, d)),
                    ),
                  ),
              ],
            ),
            for (final s in slots)
              if (s.lane < lanes)
                Positioned(
                  left: s.from * cellWidth + 2,
                  width: (s.to - s.from + 1) * cellWidth - 4,
                  top: dateHeight + s.lane * laneHeight,
                  height: laneHeight - 2,
                  child: _ItemChip(
                    slot: s,
                    weekStart: weekStart,
                    showTime: showTime,
                    onTap: () => onTapItem(s.item),
                  ),
                ),
            for (var d = 0; d < 7; d++)
              if (hidden[d] > 0)
                Positioned(
                  left: d * cellWidth + 2,
                  width: cellWidth - 4,
                  top: dateHeight + lanes * laneHeight,
                  height: laneHeight - 2,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => onTapDay(addDays(weekStart, d)),
                    child: Padding(
                      padding: const EdgeInsets.only(left: 4),
                      child: Text(
                        '+${hidden[d]}',
                        key: ValueKey(
                          'month-more-${addDays(weekStart, d).day}',
                        ),
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: neo.subtle,
                        ),
                      ),
                    ),
                  ),
                ),
          ],
        );
      },
    );
  }
}

class _DayCell extends StatelessWidget {
  const _DayCell({
    required this.day,
    required this.inMonth,
    required this.isToday,
    required this.isSelected,
    required this.dateHeight,
    required this.onTap,
  });

  final DateTime day;
  final bool inMonth;
  final bool isToday;
  final bool isSelected;
  final double dateHeight;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final neo = context.neo;
    return InkWell(
      key: ValueKey('month-day-${day.month}-${day.day}'),
      onTap: onTap,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: isSelected ? neo.primarySoft.withValues(alpha: 0.5) : null,
          border: Border(
            top: BorderSide(color: neo.grid),
            left: BorderSide(color: neo.grid.withValues(alpha: 0.6)),
          ),
        ),
        child: Align(
          alignment: Alignment.topCenter,
          child: Container(
            margin: const EdgeInsets.only(top: 2),
            width: dateHeight - 2,
            height: dateHeight - 2,
            alignment: Alignment.center,
            decoration: isToday
                ? BoxDecoration(color: neo.primary, shape: BoxShape.circle)
                : null,
            child: Text(
              '${day.day}',
              style: TextStyle(
                fontSize: 12,
                fontWeight: isToday ? FontWeight.w800 : FontWeight.w600,
                color: isToday
                    ? Colors.white
                    : inMonth
                    ? neo.ink
                    : neo.subtle.withValues(alpha: 0.5),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ItemChip extends ConsumerWidget {
  const _ItemChip({
    required this.slot,
    required this.weekStart,
    required this.showTime,
    required this.onTap,
  });

  final MonthSlot slot;
  final DateTime weekStart;
  final bool showTime;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final neo = context.neo;
    final item = slot.item;
    final b = item.block;
    final done = b?.isDone ?? false;
    // 終日の Google の予定は、アドオンで選んだ色にする
    final allDayTint = ref.watch(googleImportTintProvider);

    // 帯：日をまたいでつながる。続いている側の角は丸めない
    if (item.bar) {
      const r = Radius.circular(4);
      final color = b == null
          ? allDayAccent(neo, allDayTint)
          : neo.eventAccent(b);
      return GestureDetector(
        key: ValueKey(
          'month-item-${item.id}-${weekStart.month}-${weekStart.day}',
        ),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 5),
          alignment: Alignment.centerLeft,
          decoration: BoxDecoration(
            color: color.withValues(alpha: done ? 0.45 : 1),
            borderRadius: BorderRadius.only(
              topLeft: slot.continuesFromPrev(weekStart) ? Radius.zero : r,
              bottomLeft: slot.continuesFromPrev(weekStart) ? Radius.zero : r,
              topRight: slot.continuesToNext(weekStart) ? Radius.zero : r,
              bottomRight: slot.continuesToNext(weekStart) ? Radius.zero : r,
            ),
          ),
          child: Text(
            item.title,
            maxLines: 1,
            overflow: TextOverflow.clip,
            softWrap: false,
            style: const TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              color: Colors.white,
              height: 1.1,
            ),
          ),
        ),
      );
    }

    // 1日の中の予定：色の付いた小さな行
    final accent = b == null
        ? allDayAccent(neo, allDayTint)
        : neo.eventAccent(b);
    return GestureDetector(
      key: ValueKey('month-item-${item.id}'),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 3),
        decoration: BoxDecoration(
          color: b == null ? allDayFill(neo, allDayTint) : neo.eventFill(b),
          borderRadius: BorderRadius.circular(3),
          border: Border(left: BorderSide(color: accent, width: 2)),
        ),
        alignment: Alignment.centerLeft,
        child: Text(
          showTime && b != null ? '${hm(b.start)} ${item.title}' : item.title,
          maxLines: 1,
          overflow: TextOverflow.clip,
          softWrap: false,
          style: TextStyle(
            fontSize: 10.5,
            fontWeight: FontWeight.w600,
            color: done ? neo.subtle : neo.ink,
            decoration: done ? TextDecoration.lineThrough : null,
            height: 1.1,
          ),
        ),
      ),
    );
  }
}
