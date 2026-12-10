import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:neo_calendar/data/change_set.dart';
import 'package:neo_calendar/data/memory_repository.dart';
import 'package:neo_calendar/data/models.dart';
import 'package:neo_calendar/data/providers.dart';
import 'package:neo_calendar/features/addons/culture/culture_addon.dart';
import 'package:neo_calendar/features/addons/culture/culture_protocol.dart';
import 'package:neo_calendar/features/calendar/calendar_actions.dart';
import 'package:neo_calendar/features/calendar/widgets/timeline_layout.dart';
import 'package:neo_calendar/features/scheduler/template_expander.dart';

DateTime t(int h, [int m = 0, int day = 1]) => DateTime(2026, 12, day, h, m);

void main() {
  late MemoryRepository repo;
  late ProviderContainer container;
  late CalendarActions actions;
  var seq = 0;

  setUp(() {
    repo = MemoryRepository();
    seq = 0;
    container = ProviderContainer(
      overrides: [
        demoModeProvider.overrideWithValue(true),
        memoryRepositoryProvider.overrideWithValue(repo),
        clockProvider.overrideWithValue(() => t(10)),
        idGeneratorProvider.overrideWithValue(() => 'id${seq++}'),
      ],
    );
    actions = container.read(calendarActionsProvider);
  });

  tearDown(() => container.dispose());

  Block flex(String id, DateTime s, DateTime e, {String? todoId}) =>
      Block(id: id, title: id, start: s, end: e, todoId: todoId);
  Block fixed(String id, DateTime s, DateTime e) =>
      Block(id: id, title: id, start: s, end: e, kind: BlockKind.fixed);

  group('ChangeSet と取り消し', () {
    test('apply の戻り値を apply すると元の状態に戻る', () async {
      await repo.apply(ChangeSet(upsertBlocks: [flex('a', t(9), t(10))]));
      final inverse = await repo.apply(
        ChangeSet(
          upsertBlocks: [flex('a', t(11), t(12)), flex('new', t(13), t(14))],
          upsertTodos: const [Todo(id: 'todo', title: 'x')],
        ),
      );
      await repo.apply(inverse);
      final blocks = await repo.getBlocks(t(0), t(0, 0, 2));
      expect(blocks.map((b) => (b.id, b.start)), [('a', t(9))]);
      expect(await repo.getTodos(), isEmpty);
    });

    test('削除の取り消しで復活する', () async {
      await repo.apply(ChangeSet(upsertBlocks: [flex('a', t(9), t(10))]));
      final inverse = await repo.apply(const ChangeSet(deleteBlockIds: ['a']));
      expect(await repo.getBlocks(t(0), t(0, 0, 2)), isEmpty);
      await repo.apply(inverse);
      expect((await repo.getBlocks(t(0), t(0, 0, 2))).single.id, 'a');
    });
  });

  group('一括ずらしの溢れ処理', () {
    test('明日へ回すと翌朝の空き時間に入る', () async {
      await repo.apply(
        ChangeSet(
          upsertBlocks: [
            flex('late', t(23), t(23, 50)),
            fixed('tomorrowMeeting', t(9, 0, 2), t(10, 0, 2)),
          ],
        ),
      );
      final result = await actions.previewShift(
        t(22),
        const Duration(minutes: 30),
      );
      expect(result.overflow.map((b) => b.id), ['late']);
      final changes = await actions.buildShiftChanges(
        result,
        OverflowChoice.tomorrow,
        t(22),
      );
      await repo.apply(changes);
      final moved = (await repo.getBlocks(
        t(0, 0, 2),
        t(0, 0, 3),
      )).firstWhere((b) => b.id == 'late');
      expect(moved.start, t(10, 0, 2));
    });

    test('受信箱へ戻すとブロックが消えToDoができる', () async {
      await repo.apply(
        ChangeSet(upsertBlocks: [flex('late', t(23), t(23, 50))]),
      );
      final result = await actions.previewShift(
        t(22),
        const Duration(minutes: 30),
      );
      await repo.apply(
        await actions.buildShiftChanges(result, OverflowChoice.inbox, t(22)),
      );
      expect(await repo.getBlocks(t(0), t(0, 0, 2)), isEmpty);
      final todos = await repo.getTodos();
      expect(todos.single.title, 'late');
      expect(todos.single.estimateMin, 50);
      expect(todos.single.isUnscheduled, isTrue);
    });
  });

  group('ToDoの配置', () {
    test('今日に入れると現在時刻以降の空き時間に入る', () async {
      await repo.apply(ChangeSet(upsertBlocks: [fixed('m', t(10), t(11))]));
      const todo = Todo(id: 'todo', title: 'メール返信', estimateMin: 20);
      final block = await actions.findSlotForTodo(todo, t(0));
      expect(block!.start, t(11));
      expect(block.end, t(11, 20));
      expect(block.todoId, 'todo');
    });

    test('空き時間にまとめて入れる：入りきらないものは残る', () async {
      await repo.apply(
        ChangeSet(upsertBlocks: [fixed('m', t(10, 30), t(19, 30))]),
      );
      const todos = [
        Todo(id: 'a', title: 'a', estimateMin: 30),
        Todo(id: 'b', title: 'b', estimateMin: 30),
        Todo(id: 'c', title: 'c', estimateMin: 15),
      ];
      final changes = await actions.fillFreeTime(t(0), todos);
      // 10:00-10:30 に a、19:30-20:00 に b、c は入らない
      expect(changes.upsertBlocks.map((b) => (b.todoId, b.start)), [
        ('a', t(10)),
        ('b', t(19, 30)),
      ]);
      expect(changes.upsertTodos.map((x) => x.scheduledBlockId), [
        changes.upsertBlocks[0].id,
        changes.upsertBlocks[1].id,
      ]);
    });

    test('ToDo由来の予定を完了にするとToDoも完了になる', () async {
      await repo.apply(
        ChangeSet(
          upsertBlocks: [flex('b', t(11), t(12), todoId: 'todo')],
          upsertTodos: const [
            Todo(id: 'todo', title: 'x', scheduledBlockId: 'b'),
          ],
        ),
      );
      final block = (await repo.getBlocks(t(0), t(0, 0, 2))).single;
      await repo.apply(await actions.setDone(block, true));
      expect((await repo.getTodos()).single.done, isTrue);
    });

    test('受信箱へ戻すと既存ToDoの配置が外れる', () async {
      await repo.apply(
        ChangeSet(
          upsertBlocks: [flex('b', t(11), t(12), todoId: 'todo')],
          upsertTodos: const [
            Todo(id: 'todo', title: 'x', scheduledBlockId: 'b'),
          ],
        ),
      );
      final block = (await repo.getBlocks(t(0), t(0, 0, 2))).single;
      await repo.apply(await actions.returnToInbox(block));
      expect(await repo.getBlocks(t(0), t(0, 0, 2)), isEmpty);
      expect((await repo.getTodos()).single.isUnscheduled, isTrue);
    });

    test('空き時間の合計（作業時間 9:00〜20:00、現在時刻以降）', () {
      final free = CalendarActions.freeTime(
        [fixed('a', t(11), t(12)), flex('b', t(11, 30), t(13))],
        t(0),
        t(10),
      );
      // 10:00〜20:00 の10時間から 11:00〜13:00 の2時間を引く
      expect(free, const Duration(hours: 8));
    });
  });

  group('アドオン', () {
    test('予定パックは分割されたブロック群として同じgroupIdで登録される', () {
      final blocks = expandTemplate(
        const [
          TemplateItem(title: '準備', offsetMin: 0, durationMin: 20),
          TemplateItem(
            title: '装置稼働',
            offsetMin: 20,
            durationMin: 90,
            kind: BlockKind.fixed,
          ),
          TemplateItem(title: '記録', offsetMin: 110, durationMin: 15),
        ],
        anchor: t(13),
        groupId: 'pack:1',
        newId: () => 'id${seq++}',
      );
      expect(blocks.length, 3);
      expect(blocks.map((b) => b.groupId).toSet(), {'pack:1'});
      expect(blocks[1].start, t(13, 20));
      expect(blocks[1].end, t(14, 50));
      expect(blocks[1].kind, BlockKind.fixed);
      expect(blocks[2].start, t(14, 50));
    });

    test('グループ全体を動かす・削除する', () async {
      final blocks = expandTemplate(
        const [
          TemplateItem(title: 'a', offsetMin: 0, durationMin: 20),
          TemplateItem(title: 'b', offsetMin: 60, durationMin: 20),
        ],
        anchor: t(13),
        groupId: 'g',
        newId: () => 'id${seq++}',
      );
      await repo.apply(ChangeSet(upsertBlocks: blocks));
      await repo.apply(await actions.moveGroup('g', const Duration(days: 1)));
      final moved = await repo.getGroup('g');
      expect(moved.map((b) => b.start), [t(13, 0, 2), t(14, 0, 2)]);
      await repo.apply(await actions.deleteGroup('g'));
      expect(await repo.getGroup('g'), isEmpty);
    });

    test('培養を始めるとプロトコル通りのずらせない予定ができる', () {
      final protocol = protocolById('ecoli_overnight')!;
      final culture = Culture(
        id: 'c1',
        organism: 'E. coli',
        protocolId: protocol.id,
        startedAt: t(17),
      );
      final blocks = buildCultureBlocks(culture, protocol, () => 'id${seq++}');
      expect(blocks.length, protocol.steps.length);
      expect(blocks.every((b) => b.isFixed), isTrue);
      expect(blocks.every((b) => b.groupId == 'culture:c1'), isTrue);
      expect(blocks[1].title, 'E. coli：本培養へ植え継ぎ');
      expect(blocks[1].start, t(9, 0, 2)); // 16時間後
      expect(blocks.last.start, t(17, 0, 2)); // 24時間後
    });
  });

  test('アカウント削除用に、このユーザーのデータをすべて消せる', () async {
    await repo.apply(
      ChangeSet(
        upsertBlocks: [flex('a', t(9), t(10))],
        upsertTodos: const [Todo(id: 'todo', title: 'x')],
      ),
    );
    await repo.setAddonEnabled('a', true);
    await repo.setAddonConfig('a', {'display': 'bar'});
    await repo.deleteAllUserData();
    expect(await repo.getBlocks(t(0), t(0, 0, 3)), isEmpty);
    expect(await repo.getTodos(), isEmpty);
    expect(await repo.watchAddonEnabled().first, isEmpty);
    expect(await repo.watchAddonConfigs().first, isEmpty);
  });

  test('アドオンの設定は保存したキーだけ上書きされる', () async {
    final configs = repo.watchAddonConfigs();
    await repo.setAddonConfig('a', {'display': 'bar', 'size': 1});
    await repo.setAddonConfig('a', {'display': 'fab'});
    expect((await configs.first)['a'], {'display': 'fab', 'size': 1});
  });

  test('重なった予定はレーンに分かれる', () {
    final laid = layoutLanes([
      flex('a', t(9), t(10)),
      flex('b', t(9, 30), t(10, 30)),
      flex('c', t(10), t(11)),
      flex('d', t(12), t(13)),
    ]);
    final byId = {for (final l in laid) l.block.id: l};
    expect(byId['a']!.laneCount, 2);
    expect(byId['b']!.lane, 1);
    expect(byId['c']!.lane, 0); // a が終わったレーンを再利用
    expect(byId['d']!.laneCount, 1);
  });
}
