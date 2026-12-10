import '../core/time_utils.dart';
import '../features/addons/culture/culture_addon.dart';
import '../features/addons/culture/culture_logic.dart';
import '../features/addons/plan_pack/plan_pack_addon.dart';
import '../features/addons/shift/shift_addon.dart';
import 'change_set.dart';
import 'memory_repository.dart';
import 'models.dart';

/// デモモード用のサンプルデータ（大学院生のある1日）。
Future<void> seedDemoData(
  MemoryRepository repo, {
  required DateTime now,
  required String Function() newId,
}) async {
  final today = dateOnly(now);
  DateTime at(int h, [int m = 0, int dayOffset = 0]) =>
      DateTime(today.year, today.month, today.day + dayOffset, h, m);

  Block block(
    String title,
    DateTime s,
    int minutes, {
    BlockKind kind = BlockKind.flex,
    BlockStatus status = BlockStatus.planned,
  }) => Block(
    id: newId(),
    title: title,
    start: s,
    end: s.add(Duration(minutes: minutes)),
    kind: kind,
    status: status,
  );

  final blocks = [
    // 17:00 には培養アドオンの継代予定（ずらせない）が入る
    block('メール返信', at(8, 30), 25, status: BlockStatus.done),
    block('研究室ミーティング', at(9, 30), 60, kind: BlockKind.fixed),
    block('レポート作成（第3章）', at(10, 35), 20),
    block('レポート作成（第3章）続き', at(11, 15), 45),
    block('試料の受け取り', at(12), 15, kind: BlockKind.fixed),
    block('昼休み', at(12, 15), 45, kind: BlockKind.fixed),
    block('PCR 実験', at(13, 20), 90),
    block('講義：分子生物学', at(15), 90, kind: BlockKind.fixed),
    block('データ整理', at(16, 35), 25),
    block('論文の図を修正', at(17, 45), 40),
    // 明日
    block('ゼミ発表', at(10, 0, 1), 60, kind: BlockKind.fixed),
    block('発表スライド最終確認', at(9, 0, 1), 45),
    block('共同研究先とのオンライン会議', at(14, 0, 1), 60, kind: BlockKind.fixed),
    // 昨日・週内の予定
    block('研究室ミーティング', at(9, 30, -1), 60, kind: BlockKind.fixed),
    block('文献調査', at(13, 0, -1), 120),
    block('講義：分子生物学', at(15, 0, 2), 90, kind: BlockKind.fixed),
    block('実験ノート整理', at(11, 0, 2), 60),
  ];

  final todos = [
    Todo(id: newId(), title: '論文を1本読む', estimateMin: 60, priority: 1),
    Todo(
      id: newId(),
      title: '学会の旅費申請',
      estimateMin: 15,
      priority: 2,
      due: at(23, 59, 2),
    ),
    Todo(id: newId(), title: '試薬の発注', estimateMin: 10, priority: 2),
    Todo(id: newId(), title: '指導教員に進捗を共有', estimateMin: 20),
    Todo(id: newId(), title: '研究費の書類作成', estimateMin: 45, priority: 0),
  ];

  await repo.apply(ChangeSet(upsertBlocks: blocks, upsertTodos: todos));

  await repo.setAddonEnabled(ShiftAddon.addonId, true);
  await repo.setAddonEnabled(PlanPackAddon.addonId, true);
  await repo.setAddonEnabled(CultureAddon.addonId, true);

  await repo.savePlanPack(
    PlanPack(
      id: newId(),
      name: '実験の日（PCR → 電気泳動）',
      items: const [
        TemplateItem(title: '試薬・器具の準備', offsetMin: 0, durationMin: 20),
        TemplateItem(title: 'PCR セットアップ', offsetMin: 20, durationMin: 25),
        TemplateItem(
          title: 'サーマルサイクラー稼働',
          offsetMin: 45,
          durationMin: 90,
          kind: BlockKind.fixed,
        ),
        TemplateItem(title: 'ゲル作製', offsetMin: 60, durationMin: 30),
        TemplateItem(title: '電気泳動', offsetMin: 140, durationMin: 40),
        TemplateItem(title: '撮影・記録', offsetMin: 185, durationMin: 20),
      ],
    ),
  );
  await repo.savePlanPack(
    PlanPack(
      id: newId(),
      name: '学会出張の準備',
      items: const [
        TemplateItem(title: 'ポスター印刷', offsetMin: 0, durationMin: 30),
        TemplateItem(title: '発表練習', offsetMin: 45, durationMin: 60),
        TemplateItem(title: '荷造り', offsetMin: 120, durationMin: 40),
      ],
    ),
  );

  // 継代中の大腸菌：6日前に元株を起こし、2日おきに継代している
  var line = newCultureLine(
    id: newId(),
    nodeId: newId(),
    name: 'E. coli BL21',
    firstNodeName: '元株',
    vessel: CultureVessel.dish,
    startedAt: at(17, 0, -6),
    intervalDays: 2,
  );
  line = passage(
    line,
    line.roots.first.id,
    children: const [('継代1', CultureVessel.dish), ('継代2', CultureVessel.tube)],
    at: at(17, 0, -4),
    newId: newId,
  );
  final p1 = line.nodes.firstWhere((n) => n.name == '継代1');
  final p2 = line.nodes.firstWhere((n) => n.name == '継代2');
  line = updateNode(line, p2.copyWith(status: CultureNodeStatus.stored));
  line = passage(
    line,
    p1.id,
    children: const [('継代3', CultureVessel.dish), ('継代4', CultureVessel.flask)],
    at: at(17, 0, -2),
    newId: newId,
  );
  await repo.saveCulture(line);
  await repo.apply(syncPassageBlocks(line, const []));
}
