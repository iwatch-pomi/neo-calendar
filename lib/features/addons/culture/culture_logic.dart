import '../../../data/change_set.dart';
import '../../../data/models.dart';

/// このアドオンが作る予定の addonId。
const cultureAddonId = 'culture';

/// 継代予定の予定は30分の「ずらせない予定」として入れる。
const passageEventLength = Duration(minutes: 30);

/// 培養の次回継代予定に対応する予定のID（培養ごとに1つ）。
String passageBlockId(String nodeId) => 'culture_next_$nodeId';

/// 新しい系統（元株1つ）を作る。
CultureLine newCultureLine({
  required String id,
  required String nodeId,
  required String name,
  required String firstNodeName,
  required CultureVessel vessel,
  required DateTime startedAt,
  required int intervalDays,
}) => CultureLine(
  id: id,
  name: name,
  createdAt: startedAt,
  nodes: [
    CultureNode(
      id: nodeId,
      name: firstNodeName,
      vessel: vessel,
      startedAt: startedAt,
      intervalDays: intervalDays,
    ),
  ],
);

/// 継代先の名前の候補（「継代1」「継代2」…と、系統内で重ならない番号）。
String nextPassageName(CultureLine line, [int offset = 0]) {
  final used = {for (final n in line.nodes) n.name};
  var i = line.nodes.where((n) => n.parentId != null).length + 1 + offset;
  while (used.contains('継代$i')) {
    i++;
  }
  return '継代$i';
}

/// [parentId] の培養を継代する。
///
/// 親は「継代済み」になり、[children]（名前と容器）の数だけ子の培養ができる。
/// 子の継代間隔は親から引き継ぐ。
CultureLine passage(
  CultureLine line,
  String parentId, {
  required List<(String name, CultureVessel vessel)> children,
  required DateTime at,
  required String Function() newId,
}) {
  final parent = line.node(parentId);
  if (parent == null || children.isEmpty) return line;
  return line.copyWith(
    nodes: [
      for (final n in line.nodes)
        n.id == parentId
            ? n.copyWith(status: CultureNodeStatus.passaged, passagedAt: at)
            : n,
      for (final (name, vessel) in children)
        CultureNode(
          id: newId(),
          parentId: parentId,
          name: name,
          vessel: vessel,
          startedAt: at,
          intervalDays: parent.intervalDays,
        ),
    ],
  );
}

CultureLine updateNode(CultureLine line, CultureNode node) => line.copyWith(
  nodes: [for (final n in line.nodes) n.id == node.id ? node : n],
);

/// 培養を削除する（その培養から継代した培養もまとめて削除）。
CultureLine removeNode(CultureLine line, String nodeId) {
  final remove = <String>{nodeId};
  var changed = true;
  while (changed) {
    changed = false;
    for (final n in line.nodes) {
      if (n.parentId != null &&
          remove.contains(n.parentId) &&
          remove.add(n.id)) {
        changed = true;
      }
    }
  }
  return line.copyWith(
    nodes: [
      for (final n in line.nodes)
        if (!remove.contains(n.id)) n,
    ],
  );
}

/// 系統の「次回継代予定」を、ずらせない予定にしたもの。
List<Block> passageBlocks(CultureLine line) {
  if (line.finished) return const [];
  return [
    for (final n in line.activeNodes)
      Block(
        id: passageBlockId(n.id),
        title: '継代：${line.name}／${n.name}',
        start: n.nextPassageAt!,
        end: n.nextPassageAt!.add(passageEventLength),
        kind: BlockKind.fixed,
        addonId: cultureAddonId,
        groupId: line.groupId,
      ),
  ];
}

/// カレンダーの継代予定を、系統の今の状態に合わせる差分。
///
/// [existing] はこの系統の groupId を持つ予定。継代予定以外（以前の形式の予定）は触らない。
ChangeSet syncPassageBlocks(CultureLine? line, List<Block> existing) {
  final wanted = line == null ? const <Block>[] : passageBlocks(line);
  final wantedIds = {for (final b in wanted) b.id};
  final current = {for (final b in existing) b.id: b};
  return ChangeSet(
    upsertBlocks: [
      for (final b in wanted)
        if (current[b.id] == null ||
            current[b.id]!.start != b.start ||
            current[b.id]!.title != b.title)
          // 完了などの状態は残す
          current[b.id]?.copyWith(title: b.title, start: b.start, end: b.end) ??
              b,
    ],
    deleteBlockIds: [
      for (final b in existing)
        if (b.id.startsWith('culture_next_') && !wantedIds.contains(b.id)) b.id,
    ],
  );
}

/// ツリーを描くための配置。元株を上に、継代先を下に並べる。
class TreeLayout {
  const TreeLayout(this.positions, this.width, this.height, this.edges);

  /// 培養ID → 左上の座標。
  final Map<String, (double x, double y)> positions;
  final double width;
  final double height;

  /// 親ID → 子ID。
  final List<(String parent, String child)> edges;
}

TreeLayout layoutCultureTree(
  CultureLine line, {
  required double nodeWidth,
  required double nodeHeight,
  double hGap = 16,
  double vGap = 48,
}) {
  final positions = <String, (double, double)>{};
  final edges = <(String, String)>[];
  var maxDepth = 0;

  // 葉（子のない培養）を左から順に並べ、親はその真ん中に置く。兄弟は開始日順
  List<CultureNode> kids(String id) =>
      line.children(id)..sort((a, b) => a.startedAt.compareTo(b.startedAt));

  var cursor = 0.0;
  void place(CultureNode n, int depth) {
    if (depth > maxDepth) maxDepth = depth;
    final c = kids(n.id);
    final y = depth * (nodeHeight + vGap);
    if (c.isEmpty) {
      positions[n.id] = (cursor, y);
      cursor += nodeWidth + hGap;
      return;
    }
    for (final k in c) {
      edges.add((n.id, k.id));
      place(k, depth + 1);
    }
    // 親は子たちの真ん中に置く
    final first = positions[c.first.id]!.$1;
    final last = positions[c.last.id]!.$1;
    positions[n.id] = ((first + last) / 2, y);
  }

  final roots = line.roots..sort((a, b) => a.startedAt.compareTo(b.startedAt));
  for (final r in roots) {
    place(r, 0);
  }
  final width = roots.isEmpty ? 0.0 : cursor - hGap;
  final height = (maxDepth + 1) * (nodeHeight + vGap) - vGap;
  return TreeLayout(positions, width, height, edges);
}
