import '../../data/models.dart';

/// 一括ずらしの結果。
class ShiftResult {
  const ShiftResult({required this.moved, required this.overflow});

  /// 新しい位置に動いたブロック（変更があったものだけ）。
  final List<Block> moved;

  /// ずらした結果、その日の終わりまでに収まらなかったブロック（元の状態）。
  final List<Block> overflow;

  bool get isEmpty => moved.isEmpty && overflow.isEmpty;
}

/// NeoCalendarの中核ロジック。UI・永続化に依存しない純粋関数群。
class ShiftEngine {
  const ShiftEngine._();

  /// 想定より時間がかかったときの「まとめて後ろ倒し」。
  ///
  /// - [from] 以降に始まる、未完了の **ずらせる予定（flex）** を [delta] だけ後ろへ動かす。
  /// - [extendCurrent] が true なら、[from] の時点で進行中の flex 予定は終了時刻を延ばす
  ///   （＝「今やっている作業が延びた」）。
  /// - **ずらせない予定（fixed）** は動かさない。flex 予定が fixed に重なる場合は、
  ///   その fixed の終了時刻へ回り込む。
  /// - ずらした flex 同士は元の順番を保ち、重ならないよう前から詰める。
  /// - [dayEnd] を超えてしまう予定は [ShiftResult.overflow] に入れて返す。
  static ShiftResult shift(
    List<Block> blocks, {
    required DateTime from,
    required Duration delta,
    required DateTime dayEnd,
    bool extendCurrent = true,
  }) {
    if (delta <= Duration.zero) {
      return const ShiftResult(moved: [], overflow: []);
    }

    bool isMovable(Block b) => b.isFlex && !b.isDone && !b.start.isBefore(from);

    final movable = blocks.where(isMovable).toList()
      ..sort((a, b) => a.start.compareTo(b.start));

    final moved = <Block>[];
    final overflow = <Block>[];

    // 動かない予定（fixed、完了済み、開始済み）は障害物として扱う。
    final obstacles = <Block>[];
    for (final b in blocks) {
      if (isMovable(b) || b.isDone) continue;
      if (!b.end.isAfter(from)) continue;
      final isCurrentFlex =
          extendCurrent &&
          b.isFlex &&
          b.start.isBefore(from) &&
          b.end.isAfter(from);
      if (isCurrentFlex) {
        final extended = b.copyWith(end: b.end.add(delta));
        moved.add(extended);
        obstacles.add(extended);
      } else {
        obstacles.add(b);
      }
    }

    var cursor = from;
    for (final b in movable) {
      final desired = _latest(b.start.add(delta), cursor);
      final start = _firstFreeStart(desired, b.duration, obstacles);
      final end = start.add(b.duration);
      if (end.isAfter(dayEnd)) {
        overflow.add(b);
        continue;
      }
      final placed = b.movedTo(start);
      if (placed.start != b.start) moved.add(placed);
      cursor = end;
    }
    return ShiftResult(moved: moved, overflow: overflow);
  }

  /// [from] 以降で、長さ [duration] が入る最初の空き時間の開始時刻を返す。
  /// [dayEnd] までに入らなければ null。完了済みの予定は空きとみなす。
  static DateTime? findNextSlot(
    List<Block> blocks, {
    required DateTime from,
    required Duration duration,
    required DateTime dayEnd,
  }) {
    final obstacles = blocks.where((b) => !b.isDone).toList();
    final start = _firstFreeStart(from, duration, obstacles);
    return start.add(duration).isAfter(dayEnd) ? null : start;
  }

  static DateTime _firstFreeStart(
    DateTime desired,
    Duration duration,
    List<Block> obstacles,
  ) {
    var t = desired;
    var changed = true;
    while (changed) {
      changed = false;
      for (final o in obstacles) {
        if (o.overlaps(t, t.add(duration))) {
          t = o.end;
          changed = true;
        }
      }
    }
    return t;
  }

  static DateTime _latest(DateTime a, DateTime b) => a.isAfter(b) ? a : b;
}
