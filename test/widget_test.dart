import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:neo_calendar/app.dart';
import 'package:neo_calendar/data/demo_seed.dart';
import 'package:neo_calendar/data/memory_repository.dart';
import 'package:neo_calendar/data/models.dart';
import 'package:neo_calendar/data/providers.dart';

void main() {
  final now = DateTime(2026, 12, 1, 10, 40);
  late MemoryRepository repo;
  var seq = 0;

  setUpAll(() => initializeDateFormatting('ja'));

  Future<void> pumpApp(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1179, 2556);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    repo = MemoryRepository();
    seq = 0;
    await seedDemoData(repo, now: now, newId: () => 'seed${seq++}');
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          demoModeProvider.overrideWithValue(true),
          clockProvider.overrideWithValue(() => now),
          memoryRepositoryProvider.overrideWithValue(repo),
        ],
        child: const NeoCalendarApp(),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<List<Block>> today() =>
      repo.getBlocks(DateTime(2026, 12, 1), DateTime(2026, 12, 2));

  testWidgets('今日のタイムラインに固定・ずらせる予定とずらしバーが出る', (tester) async {
    await pumpApp(tester);
    expect(find.text('2026年12月'), findsOneWidget);
    expect(find.text('12月1日(火)'), findsOneWidget);
    expect(find.text('研究室ミーティング'), findsOneWidget);
    expect(find.text('+15分'), findsOneWidget);
    expect(find.textContaining('未配置 5件'), findsOneWidget);
  });

  testWidgets('+15分 を押すとずらせる予定だけが後ろへずれ、元に戻せる', (tester) async {
    await pumpApp(tester);
    final before = {for (final b in await today()) b.id: b};

    await tester.tap(find.text('+15分'));
    await tester.pumpAndSettle();

    final after = {for (final b in await today()) b.id: b};
    for (final b in before.values) {
      final a = after[b.id]!;
      if (b.isFixed) {
        expect(a.start, b.start, reason: '${b.title} は固定のはず');
      }
    }
    final report = after.values.firstWhere((b) => b.title == 'レポート作成（第3章）続き');
    // 11:15 → 11:30 に行きたいが、培養のOD測定(12:00)・昼休み(12:15)・
    // 誘導(13:00) という ずらせない予定 を避けて 13:15 へ回り込む
    expect(report.start, DateTime(2026, 12, 1, 13, 15));
    // 進行中の「レポート作成（第3章）」は終了が15分延びる
    final current = after.values.firstWhere((b) => b.title == 'レポート作成（第3章）');
    expect(current.end, DateTime(2026, 12, 1, 11, 10));
    expect(find.textContaining('自動で調整しました'), findsOneWidget);

    await tester.tap(find.text('元に戻す'));
    await tester.pumpAndSettle();
    final undone = {for (final b in await today()) b.id: b};
    for (final b in before.values) {
      expect(undone[b.id]!.start, b.start);
    }
  });

  testWidgets('タスクタブに未配置ToDoが出て、今日に入れられる', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.text('タスク'));
    await tester.pumpAndSettle();
    expect(find.text('試薬の発注'), findsOneWidget);

    final button = find.descendant(
      of: find
          .ancestor(of: find.text('試薬の発注'), matching: find.byType(Row))
          .first,
      matching: find.text('今日へ'),
    );
    await tester.tap(button);
    await tester.pumpAndSettle();

    final placed = (await today()).where((b) => b.title == '試薬の発注');
    expect(placed, hasLength(1));
    expect(find.textContaining('「試薬の発注」を'), findsOneWidget);
    // 配置済みのタスクには時刻のピルが出る
    await tester.pumpAndSettle(const Duration(seconds: 6));
    expect(find.textContaining('今日 '), findsWidgets);
  });

  testWidgets('タスクの絞り込み「完了」では完了したものだけ出る', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.text('タスク'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('完了'));
    await tester.pumpAndSettle();
    expect(find.text('試薬の発注'), findsNothing);
    expect(find.text('完了したタスクはまだありません'), findsOneWidget);
  });

  testWidgets('週の帯で日付を切り替えると、その日のタイムラインになる', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.byKey(const ValueKey('week-strip-12-2')));
    await tester.pumpAndSettle();
    expect(find.text('12月2日(水)'), findsOneWidget);
    expect(find.text('ゼミ発表'), findsOneWidget);
    // 今日以外ではずらしバーは出ない
    expect(find.text('+15分'), findsNothing);
  });

  testWidgets('カレンダータブの月表示で日付を選ぶと予定一覧が変わる', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.text('カレンダー'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('3').first);
    await tester.pumpAndSettle();
    expect(find.text('12月3日(木)'), findsOneWidget);
    expect(find.textContaining('講義：分子生物学'), findsOneWidget);
  });

  testWidgets('設定で週の開始曜日を日曜にすると週の帯が日曜始まりになる', (tester) async {
    await pumpApp(tester);
    expect(find.byKey(const ValueKey('week-strip-11-29')), findsNothing);
    await tester.tap(find.text('設定'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('日曜日'));
    await tester.tap(find.text('ダーク'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('ホーム'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('week-strip-11-29')), findsOneWidget);
    expect(find.byKey(const ValueKey('week-strip-11-30')), findsOneWidget);
    expect(
      Theme.of(tester.element(find.text('12月1日(火)'))).brightness,
      Brightness.dark,
    );
  });

  testWidgets('アドオン一覧から予定パックを開ける', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.text('アドオン'));
    await tester.pumpAndSettle();
    expect(find.text('複数予定の一括登録'), findsOneWidget);
    expect(find.text('微生物実験の培養管理'), findsOneWidget);

    await tester.tap(find.text('複数予定の一括登録'));
    await tester.pumpAndSettle();
    expect(find.text('実験の日（PCR → 電気泳動）'), findsOneWidget);
  });
}
