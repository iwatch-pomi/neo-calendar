import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:neo_calendar/app.dart';
import 'package:neo_calendar/data/change_set.dart';
import 'package:neo_calendar/data/memory_repository.dart';
import 'package:neo_calendar/data/models.dart';
import 'package:neo_calendar/data/providers.dart';
import 'package:neo_calendar/features/addons/ai/ai_models.dart';
import 'package:neo_calendar/features/addons/ai/ai_providers.dart';
import 'package:neo_calendar/features/addons/ai/ai_service.dart';
import 'package:neo_calendar/features/addons/ai/ai_store.dart';

/// 1回目だけ送れない AI。
class _FlakyAi extends DemoAiService {
  _FlakyAi({
    required super.getBlocks,
    required super.now,
    required super.newId,
    required super.store,
    super.plan,
  });

  bool failNext = false;

  /// アプリで処理した（AI を使わない）ことにする。[forceAi] のときはふつうの返事。
  bool local = false;
  final forced = <bool>[];

  /// 次の返事で追加する、毎日の予定の数（0 ならふつうの返事）。
  int daily = 0;

  @override
  Future<AiChatResult> chat({
    required String message,
    required AiMode mode,
    required AiTone tone,
    AiInterrupt? interrupt,
    AiInterrupt prefs = const AiInterrupt(),
    bool forceAi = false,
  }) async {
    forced.add(forceAi);
    if (failNext) {
      failNext = false;
      throw const AiException('通信できませんでした');
    }
    if (local && !forceAi) {
      final b = Block(
        id: 'local${forced.length}',
        title: '変な名前',
        start: DateTime(2026, 12, 1, 18),
        end: DateTime(2026, 12, 1, 18, 15),
        kind: BlockKind.flex,
        addonId: aiAddonId,
      );
      store.addExchange(message, '「変な名前」を入れました。');
      return AiChatResult(
        reply: '「変な名前」を入れました。',
        changes: ChangeSet(upsertBlocks: [b]),
        items: [
          AiChangeItem(
            kind: 'create',
            title: b.title,
            start: b.start,
            end: b.end,
          ),
        ],
        local: true,
      );
    }
    if (daily > 0) {
      final blocks = [
        for (var i = 0; i < daily; i++)
          Block(
            id: 'daily$i',
            title: 'TOEICの勉強',
            start: DateTime(2026, 12, 2 + i, 19),
            end: DateTime(2026, 12, 2 + i, 20),
            kind: BlockKind.flex,
            addonId: aiAddonId,
          ),
      ];
      final status = await this.status();
      return AiChatResult(
        reply: '入れました。',
        changes: ChangeSet(upsertBlocks: blocks),
        items: [
          for (final b in blocks)
            AiChangeItem(
              kind: 'create',
              title: b.title,
              start: b.start,
              end: b.end,
            ),
        ],
        usage: status.usage,
        costPercent: 20,
        local: false,
        model: 'Sonnet',
      );
    }
    return super.chat(
      message: message,
      mode: mode,
      tone: tone,
      interrupt: interrupt,
      prefs: prefs,
    );
  }
}

void main() {
  setUpAll(() => initializeDateFormatting('ja'));

  group('チャットを1件ずつ消す・コピーする', () {
    late MemoryRepository repo;
    late MemoryAiStore store;
    late _FlakyAi ai;
    String? copied;
    final now = DateTime(2026, 12, 1, 10, 40);

    Future<void> pumpChat(
      WidgetTester tester, {
      List<(String, String)> history = const [],
    }) async {
      copied = null;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied = (call.arguments as Map)['text'] as String;
          }
          return null;
        },
      );
      tester.view.physicalSize = const Size(1179, 2556);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      repo = MemoryRepository();
      await repo.setAddonEnabled(aiAddonId, true);
      await repo.setAddonConfig(aiAddonId, {'consent': true});
      var ids = 0;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            demoModeProvider.overrideWithValue(true),
            clockProvider.overrideWithValue(() => now),
            memoryRepositoryProvider.overrideWithValue(repo),
            idGeneratorProvider.overrideWithValue(() => 'id${ids++}'),
            demoAiServiceProvider.overrideWith((ref) {
              store = ref.read(demoAiStoreProvider);
              for (final (q, a) in history) {
                store.addExchange(q, a);
              }
              return ai = _FlakyAi(
                getBlocks: repo.getBlocks,
                now: () => now,
                newId: () => 'ai${ids++}',
                store: store,
                plan: AiPlan.plus,
              );
            }),
          ],
          child: const NeoCalendarApp(),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('AI').last);
      await tester.pumpAndSettle();
    }

    Future<void> send(WidgetTester tester, String text) async {
      await tester.enterText(find.byKey(const ValueKey('ai-input')), text);
      await tester.tap(find.byKey(const ValueKey('ai-send')));
      await tester.pumpAndSettle();
    }

    Future<void> choose(WidgetTester tester, int index, String item) async {
      await tester.tap(find.byKey(ValueKey('ai-menu-$index')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(item));
      await tester.pumpAndSettle();
    }

    Future<int> aiBlocks() async => (await repo.getBlocks(
      DateTime(2026, 12, 1),
      DateTime(2026, 12, 2),
    )).where((b) => b.addonId == aiAddonId).length;

    Future<List<String>> titles() async => [
      for (final b in await repo.getBlocks(
        DateTime(2026, 12, 1),
        DateTime(2026, 12, 2),
      ))
        if (b.addonId == aiAddonId) b.title,
    ];

    testWidgets('アプリで処理した結果は、［AIでやり直す］で取り消して AI に任せられる', (tester) async {
      await pumpChat(tester);
      ai.local = true;
      await send(tester, '論文を読む60分');
      expect(await titles(), ['変な名前']);
      expect(find.byKey(const ValueKey('ai-redo')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('ai-redo')));
      await tester.pumpAndSettle();
      expect(ai.forced, [false, true]);
      expect(await titles(), ['論文を読む']);
      // 前のやり取りは、画面からも履歴からも消える。AI の返事にはボタンを出さない
      expect(find.textContaining('変な名前'), findsNothing);
      expect(find.text('論文を読む60分'), findsOneWidget);
      expect(store.messages, hasLength(2));
      expect(store.messages.last.content, contains('論文を読む'));
      expect(find.byKey(const ValueKey('ai-redo')), findsNothing);
    });

    testWidgets('AIでやり直せなかったら、アプリで処理した結果に戻す', (tester) async {
      await pumpChat(tester);
      ai.local = true;
      await send(tester, '論文を読む60分');
      ai.failNext = true;
      await tester.tap(find.byKey(const ValueKey('ai-redo')));
      await tester.pumpAndSettle();
      expect(await titles(), ['変な名前']);
      expect(find.text('通信できませんでした'), findsOneWidget);
      expect(find.text('論文を読む60分'), findsOneWidget);
      expect(find.text('「変な名前」を入れました。'), findsOneWidget);
      expect(store.messages.map((m) => m.content), [
        '論文を読む60分',
        '「変な名前」を入れました。',
      ]);
      expect(find.byKey(const ValueKey('ai-redo')), findsOneWidget);
      // カードの［元に戻す］も、そのまま使える
      await tester.tap(find.text('元に戻す'));
      await tester.pumpAndSettle();
      expect(await titles(), isEmpty);
    });

    testWidgets('やり直しは、いちばん新しい返事だけ。元に戻したあとは出さない', (tester) async {
      await pumpChat(tester);
      ai.local = true;
      await send(tester, '一つ目30分');
      await send(tester, '二つ目30分');
      expect(find.byKey(const ValueKey('ai-redo')), findsOneWidget);
      await tester.tap(find.text('元に戻す').last);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('ai-redo')), findsNothing);
    });

    testWidgets('毎日の予定をたくさん入れたら、カードは畳んで出し、まとめて元に戻せる', (tester) async {
      await pumpChat(tester);
      ai.daily = 54;
      await send(tester, '毎日1時間の勉強を入れて');
      expect(find.textContaining('TOEICの勉強'), findsNWidgets(5));
      expect(find.text('ほか49件を表示'), findsOneWidget);
      Future<int> count() async => (await repo.getBlocks(
        DateTime(2026, 12, 1),
        DateTime(2027, 3, 1),
      )).where((b) => b.addonId == aiAddonId).length;
      expect(await count(), 54);

      await tester.tap(find.byKey(const ValueKey('ai-items-more')));
      await tester.pumpAndSettle();
      expect(find.textContaining('TOEICの勉強'), findsNWidgets(54));
      await tester.ensureVisible(find.text('畳む'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('畳む'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('元に戻す'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('元に戻す'));
      await tester.pumpAndSettle();
      expect(await count(), 0);
    });

    testWidgets('送ったばかりの1件だけを消せて、予定は残り、元に戻せる', (tester) async {
      await pumpChat(tester);
      await send(tester, '論文を読む60分');
      expect(store.messages, hasLength(2));
      expect(await aiBlocks(), 1);

      await choose(tester, 0, 'チャットから削除');
      expect(find.text('論文を読む60分'), findsNothing);
      expect(find.textContaining('「論文を読む」を入れました'), findsOneWidget);
      expect(store.messages.single.role, 'assistant');
      expect(await aiBlocks(), 1);

      // お知らせの［元に戻す］で、同じ場所に戻る
      await tester.tap(find.widgetWithText(SnackBarAction, '元に戻す'));
      await tester.pumpAndSettle();
      expect(find.text('論文を読む60分'), findsOneWidget);
      expect(store.messages.map((m) => m.role), ['user', 'assistant']);

      await choose(tester, 1, 'チャットから削除');
      expect(store.messages.single.content, '論文を読む60分');
      expect(await aiBlocks(), 1);
    });

    testWidgets('同じ文が2つあるときは、選んだほうを消す', (tester) async {
      await pumpChat(tester);
      await send(tester, '読書30分');
      await send(tester, '読書30分');
      final second = store.messages[2].id;
      await choose(tester, 0, 'チャットから削除');
      expect(store.messages.where((m) => m.role == 'user').single.id, second);
    });

    testWidgets('送れなかった発言を消しても、同じ文の送れた発言は残る', (tester) async {
      await pumpChat(tester);
      await send(tester, '読書30分');
      ai.failNext = true;
      await send(tester, '読書30分');
      expect(find.text('通信できませんでした'), findsOneWidget);
      await choose(tester, 2, 'チャットから削除');
      expect(store.messages, hasLength(2));
      // エラーの表示も消せる
      await choose(tester, 2, 'チャットから削除');
      expect(find.text('通信できませんでした'), findsNothing);
      expect(store.messages, hasLength(2));
    });

    testWidgets('太字の記号は太字で出し、コピーには入れない。長押しでもメニューが出る', (tester) async {
      await pumpChat(
        tester,
        history: [('いつがいい？', '空いているのは **12/24〜12/27** です。')],
      );
      final reply = find.text('空いているのは 12/24〜12/27 です。');
      expect(reply, findsOneWidget);
      await tester.longPress(reply);
      await tester.pumpAndSettle();
      await tester.tap(find.text('コピー'));
      await tester.pumpAndSettle();
      expect(copied, '空いているのは 12/24〜12/27 です。');
      expect(find.text('コピーしました'), findsOneWidget);

      await choose(tester, 0, 'コピー');
      expect(copied, 'いつがいい？');
    });

    testWidgets('予定を入れた返事のコピーには、予定の行も付く', (tester) async {
      await pumpChat(tester);
      await send(tester, '論文を読む60分');
      await choose(tester, 1, 'コピー');
      expect(copied, contains('「論文を読む」を入れました'));
      expect(copied!.split('\n').last, contains('12/1'));
    });
  });

  test('Firestore：1件だけ消し、戻すと同じ番号・時刻に戻る', () async {
    final db = FakeFirebaseFirestore();
    final col = db.collection('users/u1/aiMessages');
    for (var i = 0; i < 3; i++) {
      await col.doc('m$i').set({
        'role': i.isEven ? 'user' : 'assistant',
        'content': '文$i',
        'changes': [
          {'title': '予定$i'},
        ],
        'createdAt': Timestamp.fromMillisecondsSinceEpoch(1000 + i),
      });
    }
    final store = FirestoreAiStore(uid: 'u1', firestore: db);
    final before = (await col.doc('m1').get()).data();
    final restore = await store.deleteMessage('m1');
    expect((await store.recentMessages()).map((m) => m.id), ['m0', 'm2']);
    await restore();
    // テスト用の Firestore は、消した番号を作り直しても一覧に出さないので、文書を直接読む
    expect((await col.doc('m1').get()).data(), before);
    // もう無いものを消しても、エラーにしない
    await (await store.deleteMessage('none'))();
    expect((await col.doc('none').get()).exists, isFalse);
  });
}
