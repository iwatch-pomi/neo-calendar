import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/responsive.dart';
import '../../core/settings.dart';
import '../../core/theme.dart';
import '../../core/time_utils.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../addons/google_calendar/google_all_day.dart';
import '../home_shell.dart';
import 'block_editor.dart';
import 'widgets/timeline_layout.dart';

/// 週の表示：7日分を時間の軸で並べる。
///
/// - 日付を押す → [onTapDay]（省くと、その日を選んでホームへ）
/// - 予定を押す → [onTapBlock]（省くと、予定の編集）
/// - 空いているところを押す → [onTapEmpty]（押した時刻を30分単位で渡す。省くと何もしない）
/// - 左右にスワイプ → [onSwipe]（次の週なら 1、前の週なら -1）
///
/// 時間の軸はふだん 7〜23時。その週に範囲の外の予定があれば、そこまで広げる。
class WeekView extends ConsumerWidget {
  const WeekView({
    super.key,
    this.onTapDay,
    this.onTapBlock,
    this.onTapEmpty,
    this.onSwipe,
  });

  final ValueChanged<DateTime>? onTapDay;
  final ValueChanged<Block>? onTapBlock;
  final ValueChanged<DateTime>? onTapEmpty;
  final ValueChanged<int>? onSwipe;

  static const defaultStartHour = 7;
  static const defaultEndHour = 23;

  /// その週の予定がすべて入る時間の範囲（[defaultStartHour]〜[defaultEndHour] より狭くはしない）。
  static (int, int) hourRange(List<Block> blocks, DateTime weekStart) {
    var start = defaultStartHour;
    var end = defaultEndHour;
    for (var i = 0; i < 7; i++) {
      final day = addDays(weekStart, i);
      final next = addDays(day, 1);
      for (final b in blocks) {
        if (!b.overlaps(day, next)) continue;
        final s = b.start.isBefore(day) ? day : b.start;
        final e = b.end.isAfter(next) ? next : b.end;
        if (s.hour < start) start = s.hour;
        // 終わりは切り上げ（10:30 まで → 11時まで見せる）
        final endHour = e == next
            ? 24
            : e.hour + (e.minute > 0 || e.second > 0 ? 1 : 0);
        if (endHour > end) end = endHour;
      }
    }
    return (start, end);
  }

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
    final allDayTint = ref.watch(googleImportTintProvider);
    final (startHour, endHour) = hourRange(blocks, start);
    // 広い画面では1時間を高くして、予定の名前を読みやすくする
    final hourHeight = Responsive.isWide(context) ? 48.0 : 36.0;
    final wide = Responsive.isWide(context);
    final gutter = wide ? 44.0 : 32.0;

    void tapDay(DateTime d) {
      if (onTapDay != null) return onTapDay!(d);
      ref.read(selectedDayProvider.notifier).set(d);
      ref.read(homeTabProvider.notifier).set(HomeTab.home);
    }

    void tapBlock(Block b) {
      if (onTapBlock != null) return onTapBlock!(b);
      showBlockEditor(context, block: b);
    }

    return GestureDetector(
      onHorizontalDragEnd: onSwipe == null
          ? null
          : (d) {
              final v = d.primaryVelocity ?? 0;
              if (v.abs() < 300) return;
              onSwipe!(v < 0 ? 1 : -1);
            },
      child: Padding(
        // 右端の列が画面の縁にくっつかないように
        padding: const EdgeInsets.only(right: 8),
        child: Column(
          key: const ValueKey('week-view'),
          children: [
            Row(
              children: [
                SizedBox(width: gutter),
                for (final d in days)
                  Expanded(
                    child: InkWell(
                      key: ValueKey('week-day-${d.month}-${d.day}'),
                      borderRadius: BorderRadius.circular(10),
                      onTap: () => tapDay(d),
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
            if (allDay.any((l) => l.isNotEmpty))
              Padding(
                key: const ValueKey('week-all-day'),
                padding: const EdgeInsets.only(bottom: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: gutter,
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
                                InkWell(
                                  onTap: () => showAllDayDetail(context, e),
                                  child: Container(
                                    width: double.infinity,
                                    margin: const EdgeInsets.only(bottom: 2),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 3,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: allDayFill(neo, allDayTint),
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                    child: Text(
                                      e.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.clip,
                                      style: TextStyle(
                                        fontSize: wide ? 11 : 10,
                                        color: neo.ink,
                                      ),
                                    ),
                                  ),
                                ),
                              if (list.length > 2)
                                Text(
                                  '+${list.length - 2}',
                                  style: TextStyle(
                                    fontSize: 10,
                                    color: neo.subtle,
                                  ),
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
                  height: (endHour - startHour) * hourHeight + 16,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: gutter,
                        child: Stack(
                          children: [
                            for (var h = startHour; h < endHour; h++)
                              Positioned(
                                top: (h - startHour) * hourHeight + 1,
                                right: 6,
                                child: Text(
                                  wide ? '$h:00' : '$h',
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
                            now: now,
                            startHour: startHour,
                            endHour: endHour,
                            hourHeight: hourHeight,
                            wide: wide,
                            blocks: blocks
                                .where((b) => b.overlaps(d, addDays(d, 1)))
                                .toList(),
                            onTapBlock: tapBlock,
                            onTapEmpty: onTapEmpty,
                          ),
                        ),
                    ],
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

class _DayColumn extends StatelessWidget {
  const _DayColumn({
    required this.day,
    required this.now,
    required this.startHour,
    required this.endHour,
    required this.hourHeight,
    required this.wide,
    required this.blocks,
    required this.onTapBlock,
    required this.onTapEmpty,
  });

  final DateTime day;
  final DateTime now;
  final int startHour;
  final int endHour;
  final double hourHeight;
  final bool wide;
  final List<Block> blocks;
  final ValueChanged<Block> onTapBlock;
  final ValueChanged<DateTime>? onTapEmpty;

  @override
  Widget build(BuildContext context) {
    final neo = context.neo;
    final perMin = hourHeight / 60;
    final origin = DateTime(day.year, day.month, day.day, startHour);
    final maxY = (endHour - startHour) * hourHeight;
    double y(DateTime t) =>
        (t.difference(origin).inMinutes * perMin).clamp(0, maxY);
    final showNow = isSameDay(day, now) && y(now) > 0 && y(now) < maxY;

    return LayoutBuilder(
      builder: (context, c) {
        final width = c.maxWidth;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: onTapEmpty == null
              ? null
              : (d) {
                  // 30分単位に丸めた時刻
                  final min = (d.localPosition.dy / perMin).floor();
                  final snapped = (min ~/ 30) * 30;
                  onTapEmpty!(origin.add(Duration(minutes: snapped)));
                },
          child: Container(
            decoration: BoxDecoration(
              border: Border(left: BorderSide(color: neo.grid)),
              color: isSameDay(day, now)
                  ? neo.primarySoft.withValues(alpha: 0.25)
                  : null,
            ),
            child: Stack(
              children: [
                for (var h = 0; h < endHour - startHour; h++)
                  Positioned(
                    top: h * hourHeight,
                    left: 0,
                    right: 0,
                    child: Container(
                      height: 1,
                      color: neo.grid.withValues(alpha: 0.6),
                    ),
                  ),
                // 重なる予定は横に並べる
                for (final l in layoutLanes(blocks))
                  if (y(l.block.end) > y(l.block.start))
                    Positioned(
                      // 続けて並ぶ予定がくっついて見えないよう、上下に1pxずつすき間を空ける
                      top: y(l.block.start) + 1,
                      height: (y(l.block.end) - y(l.block.start) - 2).clamp(
                        4,
                        double.infinity,
                      ),
                      left: 1 + width * l.lane / l.laneCount,
                      width: width / l.laneCount - 2,
                      child: _WeekBlock(
                        block: l.block,
                        wide: wide,
                        onTap: () => onTapBlock(l.block),
                      ),
                    ),
                if (showNow)
                  Positioned(
                    key: const ValueKey('week-now-line'),
                    top: y(now) - 1,
                    left: 0,
                    right: 0,
                    child: Container(height: 2, color: neo.nowLine),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _WeekBlock extends StatelessWidget {
  const _WeekBlock({
    required this.block,
    required this.wide,
    required this.onTap,
  });

  final Block block;
  final bool wide;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final neo = context.neo;
    final b = block;
    return Opacity(
      opacity: neo.eventOpacity(b, done: 0.4),
      child: Material(
        color: neo.eventFill(b),
        shape: RoundedRectangleBorder(
          side: BorderSide(color: neo.eventBorder(b)),
          borderRadius: BorderRadius.circular(neo.r(4)),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: ValueKey('week-block-${b.id}'),
          onTap: onTap,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 左の色の線：予定の始まりと区切りがひと目でわかるように
              Container(
                key: ValueKey('week-block-accent-${b.id}'),
                width: wide ? 3 : 2,
                color: b.isDone ? neo.subtle : neo.eventAccent(b),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(3, 2, 2, 2),
                  child: Text(
                    wide ? '${hm(b.start)} ${b.title}' : b.title,
                    maxLines: wide ? 3 : 2,
                    overflow: TextOverflow.clip,
                    style: TextStyle(
                      fontSize: wide ? 11 : 9,
                      height: 1.15,
                      color: b.isDone ? neo.subtle : neo.ink,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
