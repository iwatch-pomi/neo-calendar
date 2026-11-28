import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme.dart';
import '../../core/time_utils.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../home_shell.dart';

/// 週ビュー：7日分を俯瞰する簡易表示。日付をタップするとその日のタイムラインへ。
class WeekScreen extends ConsumerWidget {
  const WeekScreen({super.key});

  static const _startHour = 7;
  static const _endHour = 23;
  static const _hourHeight = 34.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final neo = context.neo;
    final selected = ref.watch(selectedDayProvider);
    final start = weekStart(selected);
    final end = addDays(start, 7);
    final blocks =
        ref.watch(rangeBlocksProvider((start, end))).value ?? const <Block>[];
    final now = ref.watch(nowTickerProvider).value ?? ref.read(clockProvider)();
    final days = [for (var i = 0; i < 7; i++) addDays(start, i)];

    return Scaffold(
      appBar: AppBar(
        title: Text('${start.month}月${start.day}日〜の週'),
        actions: [
          IconButton(
            icon: const Icon(Icons.chevron_left_rounded),
            onPressed: () => ref.read(selectedDayProvider.notifier).shift(-7),
          ),
          IconButton(
            icon: const Icon(Icons.chevron_right_rounded),
            onPressed: () => ref.read(selectedDayProvider.notifier).shift(7),
          ),
        ],
      ),
      body: Column(
        children: [
          Row(
            children: [
              const SizedBox(width: 36),
              for (final d in days)
                Expanded(
                  child: InkWell(
                    onTap: () {
                      ref.read(selectedDayProvider.notifier).set(d);
                      ref.read(homeTabProvider.notifier).set(0);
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
                                    color: neo.fixed,
                                    shape: BoxShape.circle,
                                  )
                                : null,
                            child: Text(
                              formatDayShort(d),
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                color: isSameDay(d, now)
                                    ? Colors.white
                                    : neo.ink,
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
                                style: TextStyle(
                                  fontSize: 10,
                                  color: neo.subtle,
                                ),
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
      ),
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
    const perMin = WeekScreen._hourHeight / 60;
    final origin = DateTime(
      day.year,
      day.month,
      day.day,
      WeekScreen._startHour,
    );
    double y(DateTime t) => (t.difference(origin).inMinutes * perMin).clamp(
      0,
      (WeekScreen._endHour - WeekScreen._startHour) * WeekScreen._hourHeight,
    );

    return Container(
      decoration: BoxDecoration(
        border: Border(left: BorderSide(color: neo.grid)),
      ),
      child: Stack(
        children: [
          for (var h = 0; h < WeekScreen._endHour - WeekScreen._startHour; h++)
            Positioned(
              top: h * WeekScreen._hourHeight,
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
                  opacity: b.isDone ? 0.4 : 1,
                  child: Container(
                    decoration: BoxDecoration(
                      color: b.isFixed
                          ? neo.fixedFill
                          : neo.flexColor(b.colorValue).withValues(alpha: 0.75),
                      border: b.isFixed
                          ? Border.all(color: neo.fixed, width: 1.5)
                          : null,
                      borderRadius: BorderRadius.circular(4),
                    ),
                    padding: const EdgeInsets.all(2),
                    child: Text(
                      b.title,
                      maxLines: 2,
                      overflow: TextOverflow.clip,
                      style: TextStyle(
                        fontSize: 9,
                        height: 1.1,
                        color: b.isFixed ? neo.fixed : Colors.white,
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
