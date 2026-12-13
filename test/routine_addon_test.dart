import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:neo_calendar/app.dart';
import 'package:neo_calendar/core/event_tint.dart';
import 'package:neo_calendar/core/theme.dart';
import 'package:neo_calendar/data/memory_repository.dart';
import 'package:neo_calendar/data/models.dart';
import 'package:neo_calendar/data/providers.dart';
import 'package:neo_calendar/features/addons/google_calendar/google_calendar_sync.dart';
import 'package:neo_calendar/features/addons/routine/routine_addon.dart';
import 'package:neo_calendar/features/addons/routine/routine_logic.dart';

void main() {
  // 2026-12-01 は火曜日
  final now = DateTime(2026, 12, 1, 10, 40);

  Routine routine({
    String id = 'r1',
    Set<int> weekdays = const {DateTime.monday, DateTime.wednesday},
    int startMin = 9 * 60,
    int endMin = 10 * 60 + 30,
    DateTime? startDate,
    DateTime? endDate,
    EventTint tint = EventTint.blue,
    TintStrength strength = TintStrength.normal,
  }) => Routine(
    id: id,
    title: '線形代数',
    weekdays: weekdays,
    startMin: startMin,
    endMin: endMin,
    startDate: startDate ?? DateTime(2026, 10, 1),
    endDate: endDate,
    tint: tint,
    strength: strength,
  );

  group('色（BlockTint）', () {
    test('いつもの色・ふつうは色の指定なし。ほかは数にして戻せる', () {
      expect(
        const BlockTint(EventTint.standard, TintStrength.normal).value,
        isNull,
      );
      for (final t in EventTint.values) {
        for (final s in TintStrength.values) {
          final tint = BlockTint(t, s);
          if (tint.value == null) continue;
          expect(BlockTint.decode(tint.value), tint, reason: '$t $s');
        }
      }
      expect(BlockTint.decode(null), isNull);
    });

    test('色を指定した予定はその色で塗る。薄めほど背景に近い', () {
      const c = NeoColors.light;
      Block b(TintStrength s, {EventTint tint = EventTint.orange}) => Block(
        id: 'b',
        title: 'b',
        start: now,
        end: now.add(const Duration(hours: 1)),
        kind: BlockKind.fixed,
        colorValue: BlockTint(tint, s).value,
      );
      final plain = Block(
        id: 'p',
        title: 'p',
        start: now,
        end: now.add(const Duration(hours: 1)),
        kind: BlockKind.fixed,
      );
      double distance(Color a, Color z) =>
          (a.r - z.r).abs() + (a.g - z.g).abs() + (a.b - z.b).abs();
      final light = distance(c.eventFill(b(TintStrength.light)), c.timelineBg);
      final normal = distance(
        c.eventFill(b(TintStrength.normal)),
        c.timelineBg,
      );
      final strong = distance(
        c.eventFill(b(TintStrength.strong)),
        c.timelineBg,
      );
      expect(light, lessThan(normal));
      expect(normal, lessThan(strong));
      expect(c.eventAccent(b(TintStrength.normal)), EventTint.orange.color);
      expect(c.eventFill(plain), c.blockFill(true));
      expect(c.eventAccent(plain), c.blockColor(true));
      // いつもの色・薄めは、予定全体を薄く見せる
      expect(
        c.eventOpacity(b(TintStrength.light, tint: EventTint.standard)),
        lessThan(1),
      );
      expect(c.eventOpacity(b(TintStrength.light)), 1);
      expect(c.eventOpacity(plain), 1);
    });
  });

  group('ルーティン', () {
    test('設定に保存して読み戻せる。壊れたデータは読み飛ばす', () {
      final r = routine(
        endDate: DateTime(2027, 1, 31),
        strength: TintStrength.light,
      ).copyWith(note: '3号館', generatedUntil: DateTime(2027, 1, 26));
      final config = routinesToConfig([r]);
      config['routines'] = [
        ...config['routines']! as List,
        {'id': 'bad', 'title': 'x', 'weekdays': [], 'startMin': 0},
      ];
      final back = routinesFromConfig(config);
      expect(back, hasLength(1));
      final b = back.single;
      expect(b.weekdays, {DateTime.monday, DateTime.wednesday});
      expect(b.endDate, DateTime(2027, 1, 31));
      expect(b.generatedUntil, DateTime(2027, 1, 26));
      expect(b.tint, EventTint.blue);
      expect(b.strength, TintStrength.light);
      expect(b.note, '3号館');
      expect(
        b.blockOn(DateTime(2026, 12, 2)),
        r.blockOn(DateTime(2026, 12, 2)),
      );
    });

    test('曜日と時刻の表示', () {
      expect(weekdaysLabel({1, 3}), '月・水');
      expect(weekdaysLabel({1, 2, 3, 4, 5}), '平日');
      expect(weekdaysLabel({6, 7}), '土日');
      expect(weekdaysLabel({1, 2, 3, 4, 5, 6, 7}), '毎日');
      expect(minutesRange(9 * 60, 10 * 60 + 30), '9:00–10:30');
    });

    test('作ると、期間内の曜日に、今以降の予定ができる（色つき）', () {
      final r = routine(endDate: DateTime(2026, 12, 20));
      final (changes, saved) = rebuildRoutine(r, const [], now);
      final days = [for (final b in changes.upsertBlocks) b.start];
      // 12/2(水) 12/7(月) 12/9(水) 12/14(月) 12/16(水)
      expect(days, [
        DateTime(2026, 12, 2, 9),
        DateTime(2026, 12, 7, 9),
        DateTime(2026, 12, 9, 9),
        DateTime(2026, 12, 14, 9),
        DateTime(2026, 12, 16, 9),
      ]);
      final b = changes.upsertBlocks.first;
      expect(b.addonId, routineAddonId);
      expect(b.groupId, 'routine:r1');
      expect(b.isFixed, isTrue);
      expect(BlockTint.decode(b.colorValue)?.tint, EventTint.blue);
      expect(saved.generatedUntil, DateTime(2026, 12, 20));
    });

    test('今まさに行われている回も入る', () {
      final r = routine(
        weekdays: {DateTime.tuesday},
        startMin: 10 * 60,
        endMin: 11 * 60,
        endDate: DateTime(2026, 12, 1),
      );
      final (changes, _) = rebuildRoutine(r, const [], now);
      expect(changes.upsertBlocks.single.start, DateTime(2026, 12, 1, 10));
    });

    test('変えると、これからの予定を作り直す。終わった予定と完了した予定はそのまま', () {
      final r = routine(endDate: DateTime(2026, 12, 10));
      final past = r.blockOn(DateTime(2026, 11, 30));
      final done = r
          .blockOn(DateTime(2026, 12, 2))
          .copyWith(status: BlockStatus.done);
      final future = r.blockOn(DateTime(2026, 12, 7));
      final moved = r.blockOn(DateTime(2026, 12, 9));
      final changed = r.copyWith(
        weekdays: {DateTime.wednesday},
        startMin: 13 * 60,
        endMin: 14 * 60,
        tint: EventTint.pink,
      );
      final (changes, _) = rebuildRoutine(changed, [
        past,
        done,
        future,
        moved,
      ], now);
      expect(changes.deleteBlockIds, [future.id]);
      expect(changes.upsertBlocks.map((b) => b.start), [
        DateTime(2026, 12, 9, 13),
      ]);
      expect(
        BlockTint.decode(changes.upsertBlocks.single.colorValue)?.tint,
        EventTint.pink,
      );
    });

    test('足すときは、まだ作っていない日だけ。1回消した予定は戻らない', () {
      final r = routine().copyWith(generatedUntil: DateTime(2026, 12, 9));
      // 12/7 の回は消してある（休講）。12/2・12/9 はある
      final existing = [
        r.blockOn(DateTime(2026, 12, 2)),
        r.blockOn(DateTime(2026, 12, 9)),
      ];
      final (changes, updated) = extendRoutines([r], existing, now);
      final ids = changes.upsertBlocks.map((b) => b.id).toSet();
      expect(ids, isNot(contains(routineBlockId('r1', DateTime(2026, 12, 7)))));
      expect(ids, isNot(contains(routineBlockId('r1', DateTime(2026, 12, 9)))));
      expect(ids, contains(routineBlockId('r1', DateTime(2026, 12, 14))));
      final until = DateTime(
        2026,
        12,
        1,
      ).add(const Duration(days: routineHorizonDays));
      expect(updated.single.generatedUntil, until);
      expect(
        changes.upsertBlocks.every((b) => !b.start.isAfter(until)),
        isTrue,
      );
      // もう一度足しても何もしない
      final (again, _) = extendRoutines(updated, existing, now);
      expect(again.isEmpty, isTrue);
    });

    test('期間が終わったら足さない。始まる前の日は作らない', () {
      final ended = routine(endDate: DateTime(2026, 11, 30));
      final later = routine(id: 'r2', startDate: DateTime(2026, 12, 14));
      final (changes, _) = extendRoutines([ended, later], const [], now);
      expect(
        changes.upsertBlocks.every((b) => b.groupId == 'routine:r2'),
        isTrue,
      );
      expect(changes.upsertBlocks.first.start, DateTime(2026, 12, 14, 9));
    });

    test('消すときは、これからの予定だけ消す', () {
      final r = routine();
      final past = r.blockOn(DateTime(2026, 11, 30));
      final done = r
          .blockOn(DateTime(2026, 12, 2))
          .copyWith(status: BlockStatus.done);
      final future = r.blockOn(DateTime(2026, 12, 7));
      expect(removeRoutineBlocks([past, done, future], now).deleteBlockIds, [
        future.id,
      ]);
    });

    test('ルーティンの予定は Googleカレンダーに追加しない', () {
      final b = routine().blockOn(DateTime(2026, 12, 2));
      expect(GoogleAddFilter.all.accepts(b), isFalse);
      expect(GoogleAddFilter.fixed.accepts(b), isFalse);
    });
  });

  group('画面', () {
    setUpAll(() => initializeDateFormatting('ja'));

    late MemoryRepository repo;
    var seq = 0;

    Future<ProviderContainer> pump(WidgetTester tester) async {
      tester.view.physicalSize = const Size(1179, 2556);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      repo = MemoryRepository();
      seq = 0;
      await repo.setAddonEnabled(routineAddonId, true);
      final container = ProviderContainer(
        overrides: [
          demoModeProvider.overrideWithValue(true),
          clockProvider.overrideWithValue(() => now),
          memoryRepositoryProvider.overrideWithValue(repo),
          idGeneratorProvider.overrideWithValue(() => 'id${seq++}'),
        ],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const NeoCalendarApp(),
        ),
      );
      await tester.pumpAndSettle();
      return container;
    }

    Future<List<Block>> routineBlocks() async => [
      for (final b in await repo.getBlocks(
        DateTime(2026, 11, 1),
        DateTime(2027, 3, 1),
      ))
        if (b.addonId == routineAddonId) b,
    ];

    testWidgets('ルーティンを追加すると、時間割とカレンダーに入る', (tester) async {
      final container = await pump(tester);
      final nav = tester.state<NavigatorState>(find.byType(Navigator).first);
      nav.push(
        MaterialPageRoute<void>(builder: (_) => const RoutineHomeScreen()),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('曜日ごとにくり返す予定を登録'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('routine-add')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('routine-title')), 'ゼミ');
      // 曜日を選ばずに保存すると止まる
      await tester.tap(find.byKey(const ValueKey('routine-save')));
      await tester.pumpAndSettle();
      expect(find.text('曜日を1つ以上選んでください'), findsOneWidget);
      expect(await routineBlocks(), isEmpty);

      await tester.tap(find.byKey(const ValueKey('routine-weekday-3')));
      await tester.ensureVisible(
        find.byKey(const ValueKey('routine-tint-pink')),
      );
      await tester.tap(find.byKey(const ValueKey('routine-tint-pink')));
      await tester.tap(find.text('薄め'));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('routine-save')));
      await tester.pumpAndSettle();

      final saved = container.read(routinesProvider);
      expect(saved, hasLength(1));
      expect(saved.single.title, 'ゼミ');
      expect(saved.single.tint, EventTint.pink);
      expect(saved.single.strength, TintStrength.light);
      // 時間割と一覧に出る
      expect(find.text('ゼミ'), findsWidgets);
      expect(find.textContaining('水 9:00–10:30'), findsOneWidget);

      final blocks = await routineBlocks();
      expect(blocks, hasLength(routineHorizonDays ~/ 7));
      expect(
        blocks.every((b) => b.start.weekday == DateTime.wednesday),
        isTrue,
      );
      expect(
        BlockTint.decode(blocks.first.colorValue),
        const BlockTint(EventTint.pink, TintStrength.light),
      );

      // 削除すると、これからの予定も消える
      tester
          .state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger))
          .clearSnackBars();
      await tester.pumpAndSettle();
      await tester.tap(find.text('ゼミ').last);
      await tester.pumpAndSettle();
      expect(find.text('ルーティンを編集'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('このルーティンを削除'),
        300,
        scrollable: find
            .descendant(
              of: find.byType(RoutineEditorScreen),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.ensureVisible(find.text('このルーティンを削除'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('このルーティンを削除'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('削除する'));
      await tester.pumpAndSettle();
      expect(container.read(routinesProvider), isEmpty);
      expect(await routineBlocks(), isEmpty);
    });

    testWidgets('アプリを開くと、足りない日の予定が足される', (tester) async {
      MemoryRepository? seeded;
      tester.view.physicalSize = const Size(1179, 2556);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      seeded = MemoryRepository();
      await seeded.setAddonEnabled(routineAddonId, true);
      await seeded.setAddonConfig(
        routineAddonId,
        routinesToConfig([
          routine(
            weekdays: {DateTime.tuesday},
            startMin: 13 * 60,
            endMin: 14 * 60,
          ),
        ]),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            demoModeProvider.overrideWithValue(true),
            clockProvider.overrideWithValue(() => now),
            memoryRepositoryProvider.overrideWithValue(seeded),
          ],
          child: const NeoCalendarApp(),
        ),
      );
      await tester.pumpAndSettle();
      final today = await seeded.getBlocks(
        DateTime(2026, 12, 1),
        DateTime(2026, 12, 2),
      );
      expect(
        today.where((b) => b.addonId == routineAddonId).map((b) => b.start),
        [DateTime(2026, 12, 1, 13)],
      );
      // 今日のタイムラインにも出る
      expect(find.text('線形代数'), findsOneWidget);
    });
  });
}
