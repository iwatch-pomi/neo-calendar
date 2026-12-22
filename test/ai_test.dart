import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:neo_calendar/app.dart';
import 'package:neo_calendar/data/demo_seed.dart';
import 'package:neo_calendar/data/memory_repository.dart';
import 'package:neo_calendar/data/models.dart';
import 'package:neo_calendar/data/providers.dart';
import 'package:neo_calendar/features/addons/ai/ai_models.dart';
import 'package:neo_calendar/features/addons/ai/ai_providers.dart';
import 'package:neo_calendar/features/addons/ai/ai_service.dart';
import 'package:neo_calendar/features/addons/ai/ai_suggest.dart';
import 'package:neo_calendar/features/addons/ai/billing_service.dart';

void main() {
  setUpAll(() => initializeDateFormatting('ja'));

  group('AI のデータの読み取り', () {
    test('サーバーの変更（ISO の日時）をアプリの ChangeSet にする', () {
      final c = changeSetFromJson({
        'upsertBlocks': [
          {
            'id': 'b1',
            'title': '資料作成',
            'start': '2026-12-01T04:00:00.000Z',
            'end': '2026-12-01T05:00:00.000Z',
            'kind': 'flex',
            'status': 'planned',
            'todoId': 't1',
            'addonId': aiAddonId,
            'note': '',
          },
        ],
        'deleteBlockIds': ['b2'],
        'upsertTodos': [
          {
            'id': 't1',
            'title': '資料作成',
            'estimateMin': 60,
            'priority': 2,
            'scheduledBlockId': 'b1',
            'done': false,
            'due': null,
            'createdAt': '2026-11-30T00:00:00.000Z',
          },
        ],
      });
      final b = c.upsertBlocks.single;
      expect(b.start, DateTime.utc(2026, 12, 1, 4).toLocal());
      expect(b.isFlex, isTrue);
      expect(b.addonId, aiAddonId);
      expect(c.deleteBlockIds, ['b2']);
      expect(c.upsertTodos.single.scheduledBlockId, 'b1');
    });

    test('プランと残りを読む', () {
      final s = AiStatus.fromJson({
        'plan': 'plus',
        'usage': {'remainingPercent': 80, 'exhausted': false},
        'briefsLeft': 1,
        'modes': ['save', 'normal', 'boost'],
      });
      expect(s.plan, AiPlan.plus);
      expect(s.briefsLeft, 1);
      expect(s.usage.label, '今日のAI 残り80%');
      expect(s.canUse(AiMode.max), isFalse);
      expect(AiStatus.fromJson({'plan': 'gold'}).plan, AiPlan.none);
      // 今は無いプラン（プロなど）は未加入として扱う
      expect(AiStatus.fromJson({'plan': 'pro'}).plan, AiPlan.none);
    });

    test('RevenueCat のパッケージ・商品 ID からプランを決める', () {
      expect(planForIds('mini', 'x'), AiPlan.mini);
      expect(planForIds(r'$rc_monthly', 'neocalendar_ai_pro_monthly'), isNull);
      expect(
        planForIds(r'$rc_monthly', 'neocalendar.ai.plus.monthly'),
        AiPlan.plus,
      );
      expect(
        planForIds(r'$rc_monthly', 'neocalendar_mini_monthly'),
        AiPlan.mini,
      );
      expect(planForIds('product', 'premium'), isNull);
    });

    test('クイックボタンは空・重複・長すぎるものを除き、8つまで', () {
      expect(normalizeQuickActions([' 15分延長 ', '15分延長', '', 'x' * 31, 3]), [
        '15分延長',
      ]);
      expect(normalizeQuickActions(List.generate(10, (i) => '$i')).length, 8);
    });

    test('操作の記録は、画面では注意書きを省く', () {
      const note =
          '$activityPrefixユーザーが画面の［元に戻す］で、AIの変更（「資料作成」）を取り消した。'
          '取り消した予定は、ユーザーがもう一度はっきり頼まない限り入れ直さないこと。';
      expect(activityText(note), '［元に戻す］で、AIの変更（「資料作成」）を取り消した。');
    });
  });

  group('ホームのおすすめ（AI を使わない）', () {
    final day = DateTime(2026, 12, 1);
    Block b(String id, int sh, int sm, int eh, int em, {bool fixed = false}) =>
        Block(
          id: id,
          title: id,
          start: DateTime(2026, 12, 1, sh, sm),
          end: DateTime(2026, 12, 1, eh, em),
          kind: fixed ? BlockKind.fixed : BlockKind.flex,
        );

    test('長く続く予定のあとに休憩、受信箱があれば空き時間に入れる提案', () {
      final s = ruleSuggestions(
        day: day,
        now: DateTime(2026, 12, 1, 8),
        blocks: [b('授業', 9, 0, 10, 30, fixed: true), b('実験', 10, 30, 12, 0)],
        inboxCount: 3,
      );
      expect(s.map((x) => x.id), ['break', 'inbox']);
      expect(s.first.prompt, '12:00から15分の休憩を入れて');
    });

    test('ずらせる予定のない日は、組み立てを提案する。過去の日は出さない', () {
      final s = ruleSuggestions(
        day: day,
        now: DateTime(2026, 12, 1, 8),
        blocks: const [],
      );
      expect(s.map((x) => x.id), ['free', 'plan']);
      expect(
        ruleSuggestions(
          day: day,
          now: DateTime(2026, 12, 2, 8),
          blocks: const [],
        ),
        isEmpty,
      );
      final stoic = ruleSuggestions(
        day: day,
        now: DateTime(2026, 12, 1, 8),
        blocks: const [],
        tone: AiTone.stoic,
      );
      expect(stoic.first.text, contains('タスクを積もう'));
    });
  });

  group('画面', () {
    final now = DateTime(2026, 12, 1, 10, 40);
    late MemoryRepository repo;
    late DemoAiService ai;

    Future<void> pumpApp(
      WidgetTester tester, {
      AiPlan plan = AiPlan.none,
      bool consent = false,
    }) async {
      tester.view.physicalSize = const Size(1179, 2556);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      repo = MemoryRepository();
      var seq = 0;
      await seedDemoData(repo, now: now, newId: () => 'seed${seq++}');
      await repo.setAddonEnabled(aiAddonId, true);
      if (consent) await repo.setAddonConfig(aiAddonId, {'consent': true});
      var ids = 0;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            demoModeProvider.overrideWithValue(true),
            clockProvider.overrideWithValue(() => now),
            memoryRepositoryProvider.overrideWithValue(repo),
            idGeneratorProvider.overrideWithValue(() => 'id${ids++}'),
            demoAiServiceProvider.overrideWith((ref) {
              return ai = DemoAiService(
                getBlocks: repo.getBlocks,
                now: () => now,
                newId: () => 'ai${ids++}',
                store: ref.read(demoAiStoreProvider),
                plan: plan,
              );
            }),
          ],
          child: const NeoCalendarApp(),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> openChat(WidgetTester tester) async {
      await tester.tap(find.byTooltip('追加'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('AIに頼む'));
      // 同意の画面の後ろで読み込み中の表示が動き続けるので、数フレームだけ進める
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
    }

    testWidgets('同意 → プランに加入 → AIが予定を入れ、元に戻せる', (tester) async {
      await pumpApp(tester);
      // 有料プランでないうちは、ホームにおすすめを出さない
      expect(find.text('AIで更新'), findsNothing);

      await openChat(tester);
      expect(find.text('AIにデータを送ります'), findsOneWidget);
      expect(find.text('AIの学習には使われません'), findsOneWidget);
      expect(find.byKey(const ValueKey('ai-source-terms')), findsOneWidget);
      expect(find.byKey(const ValueKey('ai-source-faq')), findsOneWidget);
      await tester.tap(find.text('同意して使う'));
      await tester.pumpAndSettle();
      expect(find.text('AIアシスタントは有料プランで使えます'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('ai-open-paywall')));
      await tester.pumpAndSettle();
      expect(find.text('ミニ'), findsOneWidget);
      expect(find.text('ライト'), findsOneWidget);
      // おすすめはライトで、最初から選んである
      expect(find.text('おすすめ'), findsOneWidget);
      expect(find.text('ライトに加入（¥480/月）'), findsOneWidget);
      expect(find.text('プライバシーポリシー'), findsOneWidget);
      expect(find.text('購入を復元'), findsOneWidget);
      await tester.ensureVisible(find.byKey(const ValueKey('ai-purchase')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('ai-purchase')));
      await tester.pumpAndSettle();
      expect(ai.plan, AiPlan.plus);
      expect(find.byKey(const ValueKey('ai-input')), findsOneWidget);
      expect(find.textContaining('ライト・今日のAI 残り100%'), findsOneWidget);
      // 「ライトプランになりました」が消えるのを待つ
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();

      // ＋メニューから開いたので、入力欄に日時が入っている
      await tester.enterText(
        find.byKey(const ValueKey('ai-input')),
        '論文を読む60分',
      );
      await tester.tap(find.byKey(const ValueKey('ai-send')));
      await tester.pumpAndSettle();
      final added = (await repo.getBlocks(
        DateTime(2026, 12, 1),
        DateTime(2026, 12, 2),
      )).where((b) => b.addonId == aiAddonId).toList();
      expect(added, hasLength(1));
      expect(added.single.title, '論文を読む');
      expect(added.single.duration, const Duration(hours: 1));
      expect(find.textContaining('「論文を読む」を入れました'), findsOneWidget);
      expect(find.textContaining('今日のAIの3%'), findsOneWidget);

      await tester.tap(find.text('元に戻す'));
      await tester.pumpAndSettle();
      final after = await repo.getBlocks(
        DateTime(2026, 12, 1),
        DateTime(2026, 12, 2),
      );
      expect(after.where((b) => b.addonId == aiAddonId), isEmpty);
      expect(find.text('取り消しました'), findsOneWidget);
      expect(find.textContaining('AIの変更（「論文を読む」）を取り消した'), findsOneWidget);
    });

    testWidgets('AIが追加する予定は、ずらせる／ずらせないを設定でき、あとから切り替えられる', (tester) async {
      await pumpApp(tester, plan: AiPlan.plus, consent: true);
      await repo.setAddonConfig(aiAddonId, {'newBlockKind': 'fixed'});
      await tester.pumpAndSettle();
      await openChat(tester);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('ai-input')),
        '論文を読む60分',
      );
      await tester.tap(find.byKey(const ValueKey('ai-send')));
      await tester.pumpAndSettle();

      Future<Block> added() async => (await repo.getBlocks(
        DateTime(2026, 12, 1),
        DateTime(2026, 12, 2),
      )).singleWhere((b) => b.addonId == aiAddonId);

      // 設定どおり、ずらせない予定として入る
      expect((await added()).isFixed, isTrue);
      expect(find.text('ずらせない'), findsOneWidget);

      // 結果カードから、ずらせる予定に切り替えられる
      await tester.tap(find.byKey(const ValueKey('ai-kind-0')));
      await tester.pumpAndSettle();
      expect((await added()).isFlex, isTrue);
      expect(find.text('ずらせる'), findsOneWidget);
    });

    testWidgets('ミニ（Googleカレンダー連携だけ）では AI を使えない', (tester) async {
      await pumpApp(tester, plan: AiPlan.mini, consent: true);
      expect(find.text('AIで更新'), findsNothing);
      await openChat(tester);
      await tester.pumpAndSettle();
      expect(find.text('AIアシスタントはライト以上で使えます'), findsOneWidget);
      expect(find.byKey(const ValueKey('ai-input')), findsNothing);
    });

    testWidgets('ライトでは節約・通常・強化を選べ、最大モードは出さない', (tester) async {
      await pumpApp(tester, plan: AiPlan.plus, consent: true);
      await openChat(tester);
      for (final m in ['save', 'normal', 'boost']) {
        expect(find.byKey(ValueKey('ai-mode-$m')), findsOneWidget);
      }
      expect(find.byKey(const ValueKey('ai-mode-max')), findsNothing);
      expect(find.byIcon(Icons.lock_outline_rounded), findsNothing);
    });

    testWidgets('有料プランならホームにおすすめを出し、「AIで更新」で AI のおすすめになる', (tester) async {
      await pumpApp(tester, plan: AiPlan.plus, consent: true);
      expect(find.text('おすすめ'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('ai-brief-refresh')));
      await tester.pumpAndSettle();
      expect(find.textContaining('AIのおすすめ・'), findsOneWidget);
      expect(find.textContaining('午前の空き時間に'), findsOneWidget);
      // 使った AI の割合も、チャットと同じ書き方で出す
      expect(find.byKey(const ValueKey('ai-brief-cost')), findsOneWidget);
      expect(find.text('今日のAIの1%'), findsOneWidget);

      // おすすめをタップすると、依頼文の入ったチャットを開く
      await tester.tap(find.textContaining('午前の空き時間に'));
      await tester.pumpAndSettle();
      final field = tester.widget<TextField>(
        find.byKey(const ValueKey('ai-input')),
      );
      expect(field.controller!.text, '午前の空き時間に集中する作業を60分入れて');
    });

    test('「今日のAIの◯%」の数字：1%未満は小数1桁（最低0.1）、それ以上は整数', () {
      expect(formatAiPercent(0.5), '0.5');
      // ごくわずかでも「0.0%」とは出さない
      expect(formatAiPercent(0.04), '0.1');
      expect(formatAiPercent(1.4), '1');
      expect(formatAiPercent(2.6), '3');
    });

    testWidgets('AIの設定に、Googleカレンダーの予定は名前を読まず時間枠だけを確かめると書いてある', (tester) async {
      await pumpApp(tester, plan: AiPlan.plus, consent: true);
      await openChat(tester);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('AIアシスタントの設定'));
      await tester.pumpAndSettle();
      final note = find.byKey(const ValueKey('ai-google-note'));
      await tester.dragUntilVisible(
        note,
        find.byType(ListView),
        const Offset(0, -300),
      );
      await tester.pumpAndSettle();
      expect(note, findsOneWidget);
      expect(find.textContaining('名前やメモは、AIに送りません'), findsOneWidget);
      expect(find.textContaining('時間枠だけ'), findsOneWidget);
    });

    testWidgets('設定でストイックにすると、ホームに時間帯のひと言が出る', (tester) async {
      await pumpApp(tester, plan: AiPlan.plus, consent: true);
      expect(find.byKey(const ValueKey('ai-quote')), findsNothing);
      await repo.setAddonConfig(aiAddonId, {'tone': 'stoic'});
      await tester.pumpAndSettle();
      // 10:40 は「朝」の時間帯
      expect(find.text('朝の15分が、一日の勝ち筋を決める。'), findsOneWidget);
      // ひと言をオフにすると消える
      await repo.setAddonConfig(aiAddonId, {'quote': false});
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('ai-quote')), findsNothing);
    });
  });
}
