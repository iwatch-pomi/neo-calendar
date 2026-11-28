import '../../../data/models.dart';

/// 重なっている予定を横に並べるための配置情報。
class LaidOutBlock {
  const LaidOutBlock(this.block, this.lane, this.laneCount);
  final Block block;
  final int lane;
  final int laneCount;
}

/// 時間が重なる予定を「レーン」に振り分ける。
///
/// 互いに重なり合う予定の塊（クラスタ）ごとに、必要なレーン数で横幅を等分する。
List<LaidOutBlock> layoutLanes(List<Block> blocks) {
  final sorted = [...blocks]
    ..sort((a, b) {
      final c = a.start.compareTo(b.start);
      return c != 0 ? c : b.end.compareTo(a.end);
    });
  final result = <LaidOutBlock>[];
  var cluster = <(Block, int)>[];
  var laneEnds = <DateTime>[];
  DateTime? clusterEnd;

  void flush() {
    final count = laneEnds.length;
    for (final (b, lane) in cluster) {
      result.add(LaidOutBlock(b, lane, count));
    }
    cluster = [];
    laneEnds = [];
    clusterEnd = null;
  }

  for (final b in sorted) {
    if (clusterEnd != null && !b.start.isBefore(clusterEnd!)) flush();
    var lane = laneEnds.indexWhere((end) => !end.isAfter(b.start));
    if (lane == -1) {
      lane = laneEnds.length;
      laneEnds.add(b.end);
    } else {
      laneEnds[lane] = b.end;
    }
    cluster.add((b, lane));
    if (clusterEnd == null || b.end.isAfter(clusterEnd!)) clusterEnd = b.end;
  }
  flush();
  return result;
}
