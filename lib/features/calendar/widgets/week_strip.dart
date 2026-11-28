import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/settings.dart';
import '../../../core/theme.dart';
import '../../../core/time_utils.dart';
import '../../../data/models.dart';
import '../../../data/providers.dart';

/// ホーム上部の「週の帯」。曜日と日付を7列で並べ、タップで日付を切り替える。
/// 左右にスワイプすると前後の週へ移動する。
class WeekStrip extends ConsumerWidget {
  const WeekStrip({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final neo = context.neo;
    final selected = ref.watch(selectedDayProvider);
    final firstWeekday = ref.watch(
      settingsProvider.select((s) => s.firstWeekday),
    );
    final now = ref.watch(nowTickerProvider).value ?? ref.read(clockProvider)();
    final start = weekStart(selected, firstWeekday: firstWeekday);
    final days = [for (var i = 0; i < 7; i++) addDays(start, i)];
    final blocks =
        ref.watch(rangeBlocksProvider((start, addDays(start, 7)))).value ??
        const <Block>[];
    final notifier = ref.read(selectedDayProvider.notifier);

    return GestureDetector(
      onHorizontalDragEnd: (d) {
        final v = d.primaryVelocity ?? 0;
        if (v.abs() < 200) return;
        notifier.shift(v < 0 ? 7 : -7);
      },
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 0, 8, 4),
        child: Row(
          children: [
            for (final d in days)
              Expanded(
                child: _DayCell(
                  key: ValueKey('week-strip-${d.month}-${d.day}'),
                  day: d,
                  selected: isSameDay(d, selected),
                  today: isSameDay(d, now),
                  hasEvents: blocks.any((b) => b.overlaps(d, addDays(d, 1))),
                  onTap: () => notifier.set(d),
                  neo: neo,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _DayCell extends StatelessWidget {
  const _DayCell({
    super.key,
    required this.day,
    required this.selected,
    required this.today,
    required this.hasEvents,
    required this.onTap,
    required this.neo,
  });

  final DateTime day;
  final bool selected;
  final bool today;
  final bool hasEvents;
  final VoidCallback onTap;
  final NeoColors neo;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Column(
          children: [
            Text(
              formatWeekday(day),
              style: TextStyle(
                fontSize: 11,
                color: neo.subtle,
                fontWeight: FontWeight.w500,
              ),
            ),
            const SizedBox(height: 4),
            AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              width: 34,
              height: 34,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: selected ? neo.primary : Colors.transparent,
                shape: BoxShape.circle,
                boxShadow: selected
                    ? [
                        BoxShadow(
                          color: neo.primary.withValues(alpha: 0.35),
                          blurRadius: 8,
                          offset: const Offset(0, 3),
                        ),
                      ]
                    : null,
              ),
              child: Text(
                '${day.day}',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: selected || today
                      ? FontWeight.w800
                      : FontWeight.w600,
                  color: selected
                      ? Colors.white
                      : (today ? neo.primary : neo.ink),
                ),
              ),
            ),
            const SizedBox(height: 3),
            Container(
              width: 4,
              height: 4,
              decoration: BoxDecoration(
                color: hasEvents && !selected
                    ? neo.primary.withValues(alpha: 0.5)
                    : Colors.transparent,
                shape: BoxShape.circle,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
