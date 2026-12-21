import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/settings.dart';
import '../../core/theme.dart';
import '../../core/time_utils.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../addons/google_calendar/google_all_day.dart';
import '../home_shell.dart';

/// 週ビュー：7日分を俯瞰する簡易表示。日付をタップするとその日のタイムラインへ。
class WeekView extends ConsumerWidget {
  const WeekView({super.key});

  static const _startHour = 7;
  static const _endHour = 23;
  static const _hourHeight = 34.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final neo = context.neo;
    final selected = ref.watch(selectedDayProvider);
    final start = weekStart(
      selected,
      firstWeekday: ref.watch(settingsProvider.select((s) => s.firstWeekday)),
    );
    final end = addDays(start, 7);
    final blocks =
        ref.watch(rangeBlocksProvider((start, end))).value ?? const <Block>[];
    final now = ref.watch(nowTickerProvider).value ?? ref.read(clockProvider)();
    final days = [for (var i = 0; i < 7; i++) addDays(start, i)];
    // アドオン「Googleカレンダー連携」：終日の予定（週に1つもなければ行を出さない）
    final allDay = [for (final d in days) ref.watch(googleAllDayOnProvider(d))];

    return Column(
      children: [
        Row(
          children: [
            const SizedBox(width: 36),
            for (final d in days)
              Expanded(
                child: InkWell(
                  onTap: () {
                    ref.read(selectedDayProvider.notifier).set(d);
                    ref.read(homeTabProvider.notifier).set(HomeTab.home);
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Column(
                      children: [
                        Text(
                          formatWeekday(d),
                          style: TextStyle(fontSize: 11, color: neo.subtle),
                        ),
                        const SizedBox(height: 2),
                        Container(
                          width: 28,
                          height: 28,
                          alignment: Alignment.center,
                          decoration: isSameDay(d, now)
                              ? BoxDecoration(
                                  color: neo.primary,
                                  shape: BoxShape.circle,
                                )
                              : null,
                          child: Text(
                            formatDayShort(d),
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              color: isSameDay(d, now) ? Colors.white : neo.ink,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
        if (allDay.any((l) => l.isNotEmpty))
          Padding(
            key: const ValueKey('week-all-day'),
            padding: const EdgeInsets.only(bottom: 4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 36,
                  child: Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Text(
                      '終日',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 10, color: neo.subtle),
                    ),
                  ),
                ),
                for (final list in allDay)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 1),
                      child: Column(
                        children: [
                          for (final e in list.take(2))
                            Container(
                              width: double.infinity,
                              margin: const EdgeInsets.only(bottom: 2),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 3,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: neo.primarySoft,
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Text(
                                e.title,
                                maxLines: 1,
                                overflow: TextOverflow.clip,
                                style: TextStyle(fontSize: 10, color: neo.ink),
                              ),
                            ),
                          if (list.length > 2)
                            Text(
                              '+${list.length - 2}',
                              style: TextStyle(fontSize: 10, color: neo.subtle),
                            ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        Divider(height: 1, color: neo.grid),
        Expanded(
          child: SingleChildScrollView(
            child: SizedBox(
              height: (_endHour - _startHour) * _hourHeight + 16,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 36,
                    child: Stack(
                      children: [
                        for (var h = _startHour; h < _endHour; h++)
                          Positioned(
                            top: (h - _startHour) * _hourHeight,
                            right: 6,
                            child: Text(
                              '$h',
                              style: TextStyle(fontSize: 10, color: neo.subtle),
                            ),
                          ),
                      ],
                    ),
                  ),
                  for (final d in days)
                    Expanded(
                      child: _DayColumn(
                        day: d,
                        blocks: blocks
                            .where((b) => b.overlaps(d, addDays(d, 1)))
                            .toList(),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _DayColumn extends StatelessWidget {
  const _DayColumn({required this.day, required this.blocks});
  final DateTime day;
  final List<Block> blocks;

  @override
  Widget build(BuildContext context) {
    final neo = context.neo;
    const perMin = WeekView._hourHeight / 60;
    final origin = DateTime(day.year, day.month, day.day, WeekView._startHour);
    double y(DateTime t) => (t.difference(origin).inMinutes * perMin).clamp(
      0,
      (WeekView._endHour - WeekView._startHour) * WeekView._hourHeight,
    );

    return Container(
      decoration: BoxDecoration(
        border: Border(left: BorderSide(color: neo.grid)),
      ),
      child: Stack(
        children: [
          for (var h = 0; h < WeekView._endHour - WeekView._startHour; h++)
            Positioned(
              top: h * WeekView._hourHeight,
              left: 0,
              right: 0,
              child: Container(
                height: 1,
                color: neo.grid.withValues(alpha: 0.6),
              ),
            ),
          for (final b in blocks)
            if (y(b.end) > y(b.start))
              Positioned(
                top: y(b.start),
                height: (y(b.end) - y(b.start)).clamp(4, double.infinity),
                left: 2,
                right: 2,
                child: Opacity(
                  opacity: neo.eventOpacity(b, done: 0.4),
                  child: Container(
                    decoration: BoxDecoration(
                      color: neo.eventFill(b),
                      border: Border.all(color: neo.eventBorder(b)),
                      borderRadius: BorderRadius.circular(neo.r(4)),
                    ),
                    padding: const EdgeInsets.all(2),
                    child: Text(
                      b.title,
                      maxLines: 2,
                      overflow: TextOverflow.clip,
                      style: TextStyle(
                        fontSize: 9,
                        height: 1.1,
                        color: b.isDone ? neo.subtle : neo.ink,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ),
        ],
      ),
    );
  }
}
