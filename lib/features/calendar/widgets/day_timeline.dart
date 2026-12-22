import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../core/theme.dart';
import '../../../core/time_utils.dart';
import '../../../data/models.dart';
import 'block_tile.dart';
import 'timeline_layout.dart';

/// 1日分の縦型タイムライン。
///
/// - タップ：予定を開く／空き時間をタップで新規作成
/// - 長押ししてドラッグ：予定を移動（5分単位で吸着）
/// - 下端のつまみをドラッグ：長さを変更
class DayTimeline extends StatefulWidget {
  const DayTimeline({
    super.key,
    required this.day,
    required this.blocks,
    required this.now,
    this.hourHeight = 64,
    this.onTapBlock,
    this.onTapEmpty,
    this.onMove,
    this.onResize,
    this.canChange,
    this.iconFor,
    this.bottomPadding = 120,
  });

  final DateTime day;
  final List<Block> blocks;
  final DateTime now;
  final double hourHeight;
  final ValueChanged<Block>? onTapBlock;
  final ValueChanged<DateTime>? onTapEmpty;
  final void Function(Block block, DateTime newStart)? onMove;
  final void Function(Block block, DateTime newEnd)? onResize;

  /// 動かす・長さを変えるのを許すか（null ならすべて許す）。
  final bool Function(Block block)? canChange;
  final IconData? Function(Block block)? iconFor;
  final double bottomPadding;

  @override
  State<DayTimeline> createState() => _DayTimelineState();
}

class _DayTimelineState extends State<DayTimeline> {
  static const _gutter = 52.0;
  final _scroll = ScrollController();

  String? _draggingId;
  double _dragDy = 0;
  String? _resizingId;
  double _resizeDy = 0;

  double get _perMinute => widget.hourHeight / 60;
  DateTime get _dayStart => dateOnly(widget.day);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToInitial());
  }

  @override
  void didUpdateWidget(DayTimeline old) {
    super.didUpdateWidget(old);
    if (!isSameDay(old.day, widget.day)) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToInitial());
    }
  }

  void _scrollToInitial() {
    if (!_scroll.hasClients) return;
    final isToday = isSameDay(widget.day, widget.now);
    final hour = isToday
        ? math.max(0, widget.now.hour - 1) + widget.now.minute / 60
        : 8.0;
    _scroll.jumpTo(
      math.min(hour * widget.hourHeight, _scroll.position.maxScrollExtent),
    );
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  double _yOf(DateTime t) {
    final minutes = t.difference(_dayStart).inMinutes.clamp(0, 24 * 60);
    return minutes * _perMinute;
  }

  DateTime _timeAt(double y, {int snap = 15}) {
    final minutes = (y / _perMinute).clamp(0, 24 * 60 - snap);
    final snapped = (minutes / snap).floor() * snap;
    return _dayStart.add(Duration(minutes: snapped));
  }

  Duration _snapDelta(double dy) {
    final minutes = dy / _perMinute;
    final snapped =
        (minutes / TimeSettings.snapMinutes).round() * TimeSettings.snapMinutes;
    return Duration(minutes: snapped);
  }

  @override
  Widget build(BuildContext context) {
    final neo = context.neo;
    final totalHeight = widget.hourHeight * 24;
    final isToday = isSameDay(widget.day, widget.now);
    final laidOut = layoutLanes(widget.blocks);

    return SingleChildScrollView(
      controller: _scroll,
      padding: EdgeInsets.only(top: 8, bottom: widget.bottomPadding),
      child: SizedBox(
        height: totalHeight,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final laneArea = constraints.maxWidth - _gutter - 8;
            return Stack(
              clipBehavior: Clip.none,
              children: [
                // 空き時間タップ用の背景
                Positioned.fill(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTapUp: widget.onTapEmpty == null
                        ? null
                        : (d) =>
                              widget.onTapEmpty!(_timeAt(d.localPosition.dy)),
                  ),
                ),
                for (var h = 0; h <= 24; h++) ..._hourLine(h, neo),
                for (final lb in laidOut) _blockWidget(lb, laneArea),
                if (isToday) _nowLine(neo, constraints.maxWidth),
              ],
            );
          },
        ),
      ),
    );
  }

  List<Widget> _hourLine(int h, NeoColors neo) => [
    Positioned(
      top: h * widget.hourHeight,
      left: _gutter,
      right: 0,
      child: IgnorePointer(
        child: Container(height: 1, color: neo.grid.withValues(alpha: 0.7)),
      ),
    ),
    if (h < 24)
      Positioned(
        top: h * widget.hourHeight - 7,
        left: 0,
        width: _gutter - 8,
        child: IgnorePointer(
          child: Text(
            '$h:00',
            textAlign: TextAlign.right,
            style: TextStyle(
              fontSize: 11,
              color: neo.subtle,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
      ),
  ];

  Widget _nowLine(NeoColors neo, double width) {
    final y = _yOf(widget.now);
    return Positioned(
      top: y - 5,
      left: _gutter - 5,
      right: 0,
      child: IgnorePointer(
        child: Row(
          children: [
            Container(
              width: 10,
              height: 10,
              decoration: BoxDecoration(
                color: neo.nowLine,
                shape: BoxShape.circle,
              ),
            ),
            Expanded(child: Container(height: 1.5, color: neo.nowLine)),
          ],
        ),
      ),
    );
  }

  Widget _blockWidget(LaidOutBlock lb, double laneArea) {
    final b = lb.block;
    final dragging = _draggingId == b.id;
    final resizing = _resizingId == b.id;
    final top = _yOf(b.start) + (dragging ? _dragDy : 0);
    final baseHeight = math.max(_yOf(b.end) - _yOf(b.start), 20.0);
    final height = math.max(
      baseHeight + (resizing ? _resizeDy : 0),
      TimeSettings.snapMinutes * _perMinute * 3,
    );
    final laneWidth = laneArea / lb.laneCount;
    final isCurrent = !b.start.isAfter(widget.now) && b.end.isAfter(widget.now);
    final changeable = widget.canChange?.call(b) ?? true;
    final onMove = changeable ? widget.onMove : null;
    final onResize = changeable ? widget.onResize : null;

    return AnimatedPositioned(
      key: ValueKey(b.id),
      duration: dragging || resizing
          ? Duration.zero
          : const Duration(milliseconds: 380),
      curve: Curves.easeOutCubic,
      top: top + 1,
      left: _gutter + 4 + lb.lane * laneWidth,
      width: laneWidth - 3,
      height: height - 2,
      child: GestureDetector(
        onTap: () => widget.onTapBlock?.call(b),
        onLongPressStart: onMove == null
            ? null
            : (_) => setState(() {
                _draggingId = b.id;
                _dragDy = 0;
              }),
        onLongPressMoveUpdate: onMove == null
            ? null
            : (d) => setState(() {
                final snapped = _snapDelta(d.offsetFromOrigin.dy);
                _dragDy = snapped.inMinutes * _perMinute;
              }),
        onLongPressEnd: onMove == null
            ? null
            : (_) {
                final delta = _snapDelta(_dragDy);
                setState(() => _draggingId = null);
                if (delta != Duration.zero) onMove(b, b.start.add(delta));
              },
        child: Stack(
          children: [
            BlockTile(
              block: b,
              height: height - 2,
              isCurrent: isCurrent,
              lifted: dragging,
              addonIcon: widget.iconFor?.call(b),
            ),
            if (onResize != null && height > 30)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                height: 14,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onVerticalDragStart: (_) => setState(() {
                    _resizingId = b.id;
                    _resizeDy = 0;
                  }),
                  onVerticalDragUpdate: (d) =>
                      setState(() => _resizeDy += d.delta.dy),
                  onVerticalDragEnd: (_) {
                    final delta = _snapDelta(_resizeDy);
                    setState(() => _resizingId = null);
                    var newEnd = b.end.add(delta);
                    final minEnd = b.start.add(
                      const Duration(minutes: TimeSettings.snapMinutes),
                    );
                    if (newEnd.isBefore(minEnd)) newEnd = minEnd;
                    if (newEnd != b.end) onResize(b, newEnd);
                  },
                  child: Center(
                    child: Container(
                      width: 28,
                      height: 4,
                      decoration: BoxDecoration(
                        color: context.neo.subtle.withValues(alpha: 0.5),
                        borderRadius: BorderRadius.circular(2),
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
