import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:neo_calendar/core/event_tint.dart';
import 'package:neo_calendar/core/time_utils.dart';
import 'package:neo_calendar/features/calendar/block_editor.dart';
import 'package:neo_calendar/features/calendar/week_view.dart';
import 'package:neo_calendar/app.dart';
import 'package:neo_calendar/features/home_shell.dart';
import 'package:neo_calendar/data/change_set.dart';
import 'package:neo_calendar/data/demo_seed.dart';
import 'package:neo_calendar/data/memory_repository.dart';
import 'package:neo_calendar/data/models.dart';
import 'package:neo_calendar/data/providers.dart';
import 'package:neo_calendar/features/addons/addon_registry.dart';
import 'package:neo_calendar/features/addons/addons_screen.dart';
import 'package:neo_calendar/features/addons/shift/shift_addon.dart';
import 'package:neo_calendar/features/calendar/widgets/day_agenda.dart';
import 'package:neo_calendar/features/calendar/widgets/day_timeline.dart';

void main() {
  final now = DateTime(2026, 12, 1, 10, 40);
  late MemoryRepository repo;
  var seq = 0;

  setUpAll(() => initializeDateFormatting('ja'));

  Future<void> pumpApp(
    WidgetTester tester, {
    Future<void> Function(MemoryRepository repo)? setup,
  }) async {
    tester.view.physicalSize = const Size(1179, 2556);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    repo = MemoryRepository();
    seq = 0;
    await seedDemoData(repo, now: now, newId: () => 'seed${seq++}');
    await setup?.call(repo);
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

  testWidgets('新しい予定に色を付けられ、あとから「いつもの色」に戻せる', (tester) async {
    await pumpApp(tester);
    final ctx = tester.element(find.byType(HomeShell));
    showBlockEditor(ctx, initialStart: DateTime(2026, 12, 1, 15));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('block-tint-label')), findsOneWidget);
    expect(find.text('いつもの色'), findsOneWidget);

    await tester.enterText(find.byType(TextField).first, 'SDS-PAGE');
    await tester.tap(find.byKey(const ValueKey('block-tint-blue')));
    await tester.pump();
    expect(find.text('ブルー'), findsOneWidget);
    await tester.tap(find.text('追加'));
    await tester.pumpAndSettle();

    var added = (await today()).singleWhere((b) => b.title == 'SDS-PAGE');
    expect(
      BlockTint.decode(added.colorValue),
      const BlockTint(EventTint.blue, TintStrength.normal),
    );

    // 開き直すと選んだ色が出ていて、「いつもの色」に戻せる
    showBlockEditor(ctx, block: added);
    await tester.pumpAndSettle();
    expect(find.text('ブルー'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('block-tint-standard')));
    await tester.pump();
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    added = (await today()).singleWhere((b) => b.title == 'SDS-PAGE');
    expect(added.colorValue, isNull);
  });

  testWidgets('ホームは既定でタイムライン表示。固定・ずらせる予定とずらしバーが出る', (tester) async {
    await pumpApp(tester);
    expect(find.text('2026年12月'), findsOneWidget);
    expect(find.text('12月1日(火)'), findsOneWidget);
    expect(find.text('研究室ミーティング'), findsOneWidget);
    expect(find.text('+15分'), findsOneWidget);
    expect(find.textContaining('未配置 5件'), findsOneWidget);
    expect(find.byType(DayTimeline), findsOneWidget);
    expect(find.byType(DayAgenda), findsNothing);
  });

  testWidgets('表示切替でリストになり、もう一度押すとタイムラインに戻る', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.byKey(const ValueKey('home-view-toggle')));
    await tester.pumpAndSettle();
    expect(find.byType(DayAgenda), findsOneWidget);
    expect(find.byType(DayTimeline), findsNothing);
    // リストでは予定の隙間に「空き」の行、今日なら「いま」の線が入る
    expect(find.textContaining('空き '), findsWidgets);
    expect(find.text('10:40'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('home-view-toggle')));
    await tester.pumpAndSettle();
    expect(find.byType(DayTimeline), findsOneWidget);
  });

  testWidgets('ずらしの表示を「収納」にすると、時計ボタンから +15分 を押せる', (tester) async {
    await pumpApp(
      tester,
      setup: (repo) => repo.setAddonConfig(ShiftAddon.addonId, {
        ShiftAddon.displayKey: ShiftDisplay.fab.name,
      }),
    );
    expect(find.text('+15分'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('shift-fab')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('+15分'));
    await tester.pumpAndSettle();
    final report = (await today()).firstWhere(
      (b) => b.title == 'レポート作成（第3章）続き',
    );
    expect(report.start, DateTime(2026, 12, 1, 13));
    // 押し終えたら収納に戻る
    expect(find.text('+15分'), findsNothing);
  });

  testWidgets('アドオン「予定の自動調整」を無効にすると、ずらしの操作が消える', (tester) async {
    await pumpApp(
      tester,
      setup: (repo) => repo.setAddonEnabled(ShiftAddon.addonId, false),
    );
    expect(find.text('+15分'), findsNothing);
    expect(find.byKey(const ValueKey('shift-fab')), findsNothing);
  });

  testWidgets('検索で予定とタスクが見つかり、予定をタップするとその日を開く', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.byTooltip('検索'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '試薬');
    await tester.pumpAndSettle();
    expect(find.text('試薬の発注'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'ゼミ');
    await tester.pumpAndSettle();
    await tester.tap(find.text('ゼミ発表'));
    await tester.pumpAndSettle();
    expect(find.text('12月2日(水)'), findsOneWidget);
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
    // 11:15 → 11:30 に行きたいが、試料の受け取り(12:00)・昼休み(12:15) という
    // ずらせない予定 を避けて 13:00 へ回り込む
    expect(report.start, DateTime(2026, 12, 1, 13));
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
    await tester.pumpAndSettle();
    await tester.tap(find.text('ホーム'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('week-strip-11-29')), findsOneWidget);
    expect(find.byKey(const ValueKey('week-strip-11-30')), findsOneWidget);
  });

  testWidgets('アドオン一覧から予定パックを開ける', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.text('アドオン'));
    await tester.pumpAndSettle();
    expect(find.text('複数予定の一括登録'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('微生物実験の培養管理'),
      200,
      scrollable: _addonList,
    );
    expect(find.text('微生物実験の培養管理'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('複数予定の一括登録'),
      -200,
      scrollable: _addonList,
    );
    await tester.tap(find.text('複数予定の一括登録'));
    await tester.pumpAndSettle();
    expect(find.text('実験の日（PCR → 電気泳動）'), findsOneWidget);
  });

  testWidgets('アドオン一覧のプレビュー画像を大きく見られ、そこからオンにできる', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.text('アドオン'));
    await tester.pumpAndSettle();
    // すべてのアドオンに、使い方の分かる画像がある
    for (final addon in addonRegistry) {
      expect(addon.previews, isNotEmpty, reason: addon.id);
    }
    expect(
      find.byKey(const ValueKey('addon-preview-auto_shift-0')),
      findsOneWidget,
    );

    // オフのアドオン（Googleカレンダー連携）の2枚目を開く
    await tester.tap(
      find.byKey(const ValueKey('addon-preview-google_calendar-1')),
    );
    await tester.pumpAndSettle();
    expect(find.text('「編集する」なら、時間やタイトルの変更がGoogleにも反映されます'), findsOneWidget);
    // めくると次の説明になる
    await tester.drag(find.byType(PageView), const Offset(-300, 0));
    await tester.pumpAndSettle();
    expect(find.text('取り込むカレンダーを選べます。アプリを開くたびに自動で同期'), findsOneWidget);

    // 有料のアドオンなので、未加入なら有料プランの画面が開き、まだオンにならない
    await tester.tap(find.byKey(const ValueKey('addon-preview-enable')));
    await tester.pumpAndSettle();
    expect(find.text('有料プラン'), findsOneWidget);
    expect(
      await repo.watchAddonEnabled().first,
      isNot(containsPair('google_calendar', true)),
    );
    // ミニ（最初に選ばれている）に加入すると、そのままオンになる
    expect(find.text('ミニに加入（¥150/月）'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('ai-purchase')));
    await tester.pumpAndSettle();
    expect(
      await repo.watchAddonEnabled().first,
      containsPair('google_calendar', true),
    );
    expect(find.text('開く'), findsOneWidget);
  });

  testWidgets('有料のアドオンは、未加入ならスイッチを入れずに有料プランの画面を開く', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.text('アドオン'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('addon-switch-ai_assistant')),
      300,
      scrollable: _addonList,
    );
    await tester.tap(find.byKey(const ValueKey('addon-switch-ai_assistant')));
    await tester.pumpAndSettle();
    expect(find.text('有料プラン'), findsOneWidget);
    expect(find.text('ライトに加入（¥480/月）'), findsOneWidget);

    // 加入せずに戻ると、オフのまま。下のタブも増えない
    Navigator.of(tester.element(find.text('有料プラン'))).pop();
    await tester.pumpAndSettle();
    expect(
      await repo.watchAddonEnabled().first,
      isNot(containsPair('ai_assistant', true)),
    );
    expect(find.byKey(const ValueKey('tab-${HomeTab.ai}')), findsNothing);
  });

  testWidgets('AIアシスタントをオンにすると、下のタブに AI が増える', (tester) async {
    await pumpApp(
      tester,
      setup: (repo) async {
        await repo.setAddonEnabled('ai_assistant', true);
        await repo.setAddonConfig('ai_assistant', {'consent': true});
      },
    );
    expect(find.byKey(const ValueKey('tab-${HomeTab.ai}')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('tab-${HomeTab.ai}')));
    await tester.pumpAndSettle();
    expect(find.text('AIアシスタント'), findsWidgets);
    // 未加入なので、加入への案内が出る
    expect(find.byKey(const ValueKey('ai-open-paywall')), findsOneWidget);

    // オフにすると、タブは消えてホームに戻る
    await repo.setAddonEnabled('ai_assistant', false);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('tab-${HomeTab.ai}')), findsNothing);
    expect(find.text('研究室ミーティング'), findsOneWidget);
  });

  testWidgets('Googleカレンダーの終日の予定は、ホームとカレンダーの日付の上に出る', (tester) async {
    await pumpApp(
      tester,
      setup: (repo) async {
        await repo.setAddonEnabled('google_calendar', true);
        await repo.setAddonConfig('google_calendar', {
          'account': 'me@example.com',
          'allDay': [
            {
              'id': 'd1',
              'c': 'me',
              't': '学会',
              's': '2026-12-01',
              'e': '2026-12-03',
            },
            {
              'id': 'd2',
              'c': 'me',
              't': '来週の休み',
              's': '2026-12-08',
              'e': '2026-12-09',
            },
          ],
        });
      },
    );
    expect(find.byKey(const ValueKey('all-day-strip')), findsOneWidget);
    expect(find.text('学会'), findsOneWidget);
    expect(find.text('来週の休み'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('all-day-d1')));
    await tester.pumpAndSettle();
    expect(find.text('12月1日(火)〜12月2日(水)（終日）'), findsOneWidget);
    await tester.tap(find.text('閉じる'));
    await tester.pumpAndSettle();

    // カレンダー（月）でも、選んだ日の上に出る
    await tester.tap(find.text('カレンダー'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('all-day-d1')), findsOneWidget);
  });

  group('Googleカレンダーから取り込んだ予定', () {
    final gStart = DateTime(2026, 12, 1, 11, 30);
    Future<void> pumpWithGoogle(WidgetTester tester, String? mode) => pumpApp(
      tester,
      setup: (repo) async {
        await repo.setAddonEnabled('google_calendar', true);
        await repo.setAddonConfig('google_calendar', {
          'account': 'me@example.com',
          'mode': ?mode,
        });
        await repo.apply(
          ChangeSet(
            upsertBlocks: [
              Block(
                id: 'gcal_me_e1',
                title: 'Googleの会議',
                start: gStart,
                end: gStart.add(const Duration(hours: 1)),
                kind: BlockKind.fixed,
                addonId: 'google_calendar',
                externalId: 'e1',
                externalCalendarId: 'me',
              ),
            ],
          ),
        );
      },
    );

    Future<Block> googleBlock() async =>
        (await today()).firstWhere((b) => b.id == 'gcal_me_e1');

    /// 予定を長押しして、1時間ぶん下へ動かす。
    Future<void> longPressDrag(WidgetTester tester) async {
      final g = await tester.startGesture(
        tester.getCenter(find.text('Googleの会議')),
      );
      await tester.pump(const Duration(milliseconds: 700));
      await g.moveBy(const Offset(0, 32));
      await tester.pump();
      await g.moveBy(const Offset(0, 32));
      await tester.pump();
      await g.up();
      await tester.pumpAndSettle();
    }

    for (final mode in [null, 'view']) {
      testWidgets('「見るだけ」（mode: $mode）では、編集も長押しの移動もできない', (tester) async {
        await pumpWithGoogle(tester, mode);

        await longPressDrag(tester);
        expect((await googleBlock()).start, gStart);

        await tester.tap(find.text('Googleの会議'));
        await tester.pumpAndSettle();
        final title = tester.widget<TextField>(
          find.widgetWithText(TextField, 'Googleの会議'),
        );
        expect(title.enabled, isFalse);
        expect(
          tester
              .widget<OutlinedButton>(
                find.widgetWithText(OutlinedButton, '11:30'),
              )
              .onPressed,
          isNull,
        );
        expect(find.text('削除'), findsNothing);
        expect(find.textContaining('見るだけ'), findsOneWidget);
        // 完了と通知はラボカレだけの情報なので、変えられる
        expect(find.text('完了'), findsOneWidget);
        await tester.tap(find.text('通知を保存'));
        await tester.pumpAndSettle();
        final b = await googleBlock();
        expect(b.start, gStart);
        expect(b.title, 'Googleの会議');
      });
    }

    testWidgets('「編集する」なら、編集も長押しの移動もできる', (tester) async {
      await pumpWithGoogle(tester, 'edit');

      await longPressDrag(tester);
      expect((await googleBlock()).start, gStart.add(const Duration(hours: 1)));

      await tester.tap(find.text('Googleの会議'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<TextField>(find.widgetWithText(TextField, 'Googleの会議'))
            .enabled,
        isNot(isFalse),
      );
      expect(find.text('削除'), findsOneWidget);
      expect(find.text('保存'), findsOneWidget);
    });
  });

  testWidgets('ホームを1ヶ月表示にすると、日をまたぐ予定と終日の予定がつながった帯で出る', (tester) async {
    await pumpApp(
      tester,
      setup: (repo) async {
        // 12/3 18:00〜12/5 12:00 の学会（日をまたぐ予定）
        await repo.apply(
          ChangeSet(
            upsertBlocks: [
              Block(
                id: 'trip',
                title: '学会',
                start: DateTime(2026, 12, 3, 18),
                end: DateTime(2026, 12, 5, 12),
                kind: BlockKind.fixed,
              ),
            ],
          ),
        );
        await repo.setAddonEnabled('google_calendar', true);
        await repo.setAddonConfig('google_calendar', {
          'account': 'me@example.com',
          'allDay': [
            // 週をまたぐ終日の予定（12/6〜12/8）
            {
              'id': 'd1',
              'c': 'me',
              't': '集中講義',
              's': '2026-12-06',
              'e': '2026-12-09',
            },
          ],
        });
      },
    );
    await tester.tap(find.byKey(const ValueKey('home-span-month')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('home-month')), findsOneWidget);
    expect(find.text('12月'), findsOneWidget);

    // 学会は3日ぶんの幅の1本の帯
    final trip = find.byKey(const ValueKey('month-item-trip-11-30'));
    expect(trip, findsOneWidget);
    final cell = tester.getSize(find.byKey(const ValueKey('month-day-12-3')));
    expect(tester.getSize(trip).width, closeTo(cell.width * 3 - 4, 1));

    // 集中講義は、日曜までの帯と、次の週の月・火の帯に分かれてつながる（月曜はじまり）
    expect(
      find.byKey(const ValueKey('month-item-allday-me-d1-11-30')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('month-item-allday-me-d1-12-7')),
      findsOneWidget,
    );

    // ふつうの予定は、その日のマスに出る
    expect(find.text('研究室ミーティング'), findsWidgets);

    // 次の月へ
    await tester.tap(find.byKey(const ValueKey('home-month-next')));
    await tester.pumpAndSettle();
    expect(find.text('1月'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('home-month-prev')));
    await tester.pumpAndSettle();

    // 日付を押すと、その日の1日表示に戻る
    await tester.tap(find.byKey(const ValueKey('month-day-12-4')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('home-month')), findsNothing);
    expect(find.text('12月4日(金)'), findsOneWidget);
  });

  testWidgets('ホームを1週間の表示にでき、予定を開く・日付で1日に戻る・前後の週へ動ける', (tester) async {
    await pumpApp(
      tester,
      setup: (repo) async {
        await repo.apply(
          ChangeSet(
            upsertBlocks: [
              // 朝早い予定（ふだんの 7時より前）→ 時間の軸がそこまで広がる
              Block(
                id: 'early',
                title: '早朝の観察',
                start: DateTime(2026, 12, 3, 5),
                end: DateTime(2026, 12, 3, 6),
                kind: BlockKind.fixed,
              ),
              // 時刻が続く2つ（同じ色のずらせる予定）
              Block(
                id: 'p1',
                title: '菌体回収',
                start: DateTime(2026, 12, 2, 9),
                end: DateTime(2026, 12, 2, 11),
                kind: BlockKind.flex,
              ),
              Block(
                id: 'p2',
                title: '超音波破砕',
                start: DateTime(2026, 12, 2, 11),
                end: DateTime(2026, 12, 2, 12),
                kind: BlockKind.flex,
              ),
              // 同じ時間に重なる2つ → 横に並ぶ
              Block(
                id: 'a',
                title: '実験A',
                start: DateTime(2026, 12, 4, 13),
                end: DateTime(2026, 12, 4, 15),
                kind: BlockKind.flex,
              ),
              Block(
                id: 'b',
                title: '実験B',
                start: DateTime(2026, 12, 4, 14),
                end: DateTime(2026, 12, 4, 16),
                kind: BlockKind.flex,
              ),
            ],
          ),
        );
      },
    );
    await tester.tap(find.byKey(const ValueKey('home-span-week')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('week-view')), findsOneWidget);
    // 月曜はじまりの週（11/30〜12/6）
    expect(find.text('11/30〜12/6'), findsOneWidget);
    expect(find.byKey(const ValueKey('week-now-line')), findsOneWidget);
    // 1日の表示だけのもの（週の帯・ずらしの操作）は出さない
    expect(find.text('遅れた？'), findsNothing);

    // 重なる予定は横に並び、同じ幅になる
    final a = tester.getRect(find.byKey(const ValueKey('week-block-a')));
    final b = tester.getRect(find.byKey(const ValueKey('week-block-b')));
    expect(b.left, greaterThan(a.left));
    expect(b.width, closeTo(a.width, 0.5));

    // 続けて並ぶ予定は、すき間と左の色の線で区切られる
    final p1 = tester.getRect(find.byKey(const ValueKey('week-block-p1')));
    final p2 = tester.getRect(find.byKey(const ValueKey('week-block-p2')));
    expect(p2.top - p1.bottom, greaterThanOrEqualTo(2));
    expect(find.byKey(const ValueKey('week-block-accent-p2')), findsOneWidget);

    // 早朝の予定も時間の軸に入る
    expect(find.byKey(const ValueKey('week-block-early')), findsOneWidget);

    // 予定を押すと編集が開く
    await tester.tap(find.byKey(const ValueKey('week-block-a')));
    await tester.pumpAndSettle();
    expect(find.text('実験A'), findsWidgets);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('home-week-next')), findsOneWidget);

    // 次の週・前の週
    await tester.tap(find.byKey(const ValueKey('home-week-next')));
    await tester.pumpAndSettle();
    expect(find.text('12/7〜12/13'), findsOneWidget);
    expect(find.text('今週へ'), findsOneWidget);
    await tester.tap(find.text('今週へ'));
    await tester.pumpAndSettle();
    expect(find.text('11/30〜12/6'), findsOneWidget);

    // 日付を押すと、その日の1日表示になる
    await tester.tap(find.byKey(const ValueKey('week-day-12-4')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('week-view')), findsNothing);
    expect(find.text('12月4日(金)'), findsOneWidget);
  });

  test('週の表示の時間の軸は、その週の予定に合わせて広がる', () {
    final start = DateTime(2026, 11, 30);
    expect(WeekView.hourRange(const [], start), (7, 23));
    Block at(DateTime s, DateTime e) =>
        Block(id: '${s.hashCode}', title: 'x', start: s, end: e);
    expect(
      WeekView.hourRange([
        at(DateTime(2026, 12, 1, 5, 30), DateTime(2026, 12, 1, 6)),
        at(DateTime(2026, 12, 2, 22), DateTime(2026, 12, 2, 23, 30)),
      ], start),
      (5, 24),
    );
    // 週の外の予定は数えない
    expect(
      WeekView.hourRange([
        at(DateTime(2026, 12, 8, 3), DateTime(2026, 12, 8, 4)),
      ], start),
      (7, 23),
    );
  });

  test('週の期間の書き方', () {
    expect(formatWeekRange(DateTime(2026, 12, 7)), '12月7日〜13日');
    expect(formatWeekRange(DateTime(2026, 11, 30)), '11月30日〜12月6日');
    expect(formatWeekRange(DateTime(2026, 11, 30), short: true), '11/30〜12/6');
  });

  testWidgets('PC など横に広い画面では、タブを左に縦に並べる', (tester) async {
    await pumpApp(tester);
    tester.view
      ..physicalSize = const Size(1440, 900)
      ..devicePixelRatio = 1;
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('side-tabs')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('tab-${HomeTab.settings}')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('settings-plan')), findsOneWidget);
    // 設定は読みやすい幅で、中央に置く
    final r = tester.getRect(find.byKey(const ValueKey('settings-plan')));
    expect(r.width, lessThanOrEqualTo(760));
  });

  testWidgets('設定から有料プランの画面を開け、利用規約とプライバシーポリシーがある', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.text('設定'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('settings-privacy')),
      300,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.byKey(const ValueKey('settings-terms')), findsOneWidget);
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('settings-plan')),
      -300,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.tap(find.byKey(const ValueKey('settings-plan')));
    await tester.pumpAndSettle();
    expect(find.text('有料プラン'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('paywall-privacy')),
      300,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.byKey(const ValueKey('paywall-terms')), findsOneWidget);
  });

  testWidgets('培養管理：横に広がった系統図は縮小して全体を見せ、全画面で拡大できる', (tester) async {
    await pumpApp(tester);
    final seeded = (await repo.watchCultures().first).single;
    final root = seeded.roots.first;
    // 1つの培養から8本に継代して、横に広げる
    await repo.saveCulture(
      CultureLine(
        id: seeded.id,
        name: seeded.name,
        createdAt: seeded.createdAt,
        nodes: [
          root,
          for (var i = 1; i <= 8; i++)
            CultureNode(
              id: 'wide$i',
              name: '広げた$i',
              parentId: root.id,
              startedAt: now,
            ),
        ],
      ),
    );
    await tester.tap(find.text('アドオン'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('微生物実験の培養管理'),
      200,
      scrollable: _addonList,
    );
    await tester.tap(find.text('微生物実験の培養管理'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(seeded.name));
    await tester.pumpAndSettle();

    // 縮小されて、すべての培養が画面の幅に収まる
    expect(find.byKey(const ValueKey('culture-tree-fitted')), findsOneWidget);
    final width = tester.view.physicalSize.width / tester.view.devicePixelRatio;
    for (var i = 1; i <= 8; i++) {
      final r = tester.getRect(find.byKey(ValueKey('culture-node-wide$i')));
      expect(r.left, greaterThanOrEqualTo(0));
      expect(r.right, lessThanOrEqualTo(width));
    }

    // 全画面で開き、培養をタップすると選んで戻る
    await tester.tap(find.byKey(const ValueKey('culture-tree-zoom')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('culture-tree-viewer')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('culture-node-wide8')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('culture-tree-viewer')), findsNothing);
    expect(find.text('広げた8'), findsWidgets);
  });

  testWidgets('アドオンをオンにすると、どこで使えるかと「開く」が出る', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.text('アドオン'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('addon-switch-routine')),
      300,
      scrollable: _addonList,
    );
    expect(find.byKey(const ValueKey('addon-open-routine')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('addon-switch-routine')));
    await tester.pumpAndSettle();
    expect(find.textContaining('「ルーティン（時間割）」をオンにしました'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('addon-open-routine')),
      100,
      scrollable: _addonList,
    );
    expect(find.textContaining('時間割を登録すると'), findsWidgets);
    await tester.tap(find.byKey(const ValueKey('addon-open-routine')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('addon-open-routine')), findsNothing);
  });

  testWidgets('培養管理：右上の＋から、継代や元株の追加・系統の編集ができる', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.text('アドオン'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('微生物実験の培養管理'),
      200,
      scrollable: _addonList,
    );
    await tester.tap(find.text('微生物実験の培養管理'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('E. coli BL21'));
    await tester.pumpAndSettle();
    final before = (await repo.watchCultures().first).single.roots.length;

    await tester.tap(find.byKey(const ValueKey('culture-menu')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('culture-menu-passage')), findsOneWidget);
    expect(find.text('名前を変更'), findsOneWidget);
    expect(find.text('系統を削除'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('culture-menu-root')));
    await tester.pumpAndSettle();
    expect((await repo.watchCultures().first).single.roots.length, before + 1);
  });

  testWidgets('培養管理：系統ツリーから継代すると、次回継代がずらせない予定になる', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.text('アドオン'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('微生物実験の培養管理'),
      200,
      scrollable: _addonList,
    );
    await tester.tap(find.text('微生物実験の培養管理'));
    await tester.pumpAndSettle();
    expect(find.text('E. coli BL21'), findsOneWidget);

    await tester.tap(find.text('E. coli BL21'));
    await tester.pumpAndSettle();
    final line = (await repo.watchCultures().first).single;
    for (final n in line.nodes) {
      expect(find.byKey(ValueKey('culture-node-${n.id}')), findsOneWidget);
    }

    final p4 = line.nodes.firstWhere((n) => n.name == '継代4');
    await tester.tap(find.byKey(ValueKey('culture-node-${p4.id}')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.widgetWithText(FilledButton, '継代する'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '継代する'));
    await tester.pumpAndSettle();
    expect(find.text('継代4 を継代'), findsOneWidget);
    await tester.tap(find.text('2本'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '継代する').last);
    await tester.pumpAndSettle();

    final blocks = await repo.getBlocks(
      DateTime(2026, 12, 1),
      DateTime(2026, 12, 5),
    );
    final passages = blocks.where((b) => b.title.startsWith('継代：')).toList();
    expect(passages.map((b) => b.title).toSet(), {
      '継代：E. coli BL21／継代3',
      '継代：E. coli BL21／継代5',
      '継代：E. coli BL21／継代6',
    });
    expect(passages.every((b) => b.isFixed), isTrue);
    final p5 = passages.firstWhere((b) => b.title.endsWith('継代5'));
    expect(p5.start, DateTime(2026, 12, 3, 10, 40));
  });
}

/// アドオン一覧の縦のスクロール（プレビュー画像の横のスクロールと区別する）。
final _addonList = find.descendant(
  of: find.byType(AddonsScreen),
  matching: find.byWidgetPredicate(
    (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
  ),
);
