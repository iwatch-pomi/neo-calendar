import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:neo_calendar/app.dart';
import 'package:neo_calendar/data/change_set.dart';
import 'package:neo_calendar/data/demo_seed.dart';
import 'package:neo_calendar/data/firestore_repository.dart';
import 'package:neo_calendar/data/memory_repository.dart';
import 'package:neo_calendar/data/models.dart';
import 'package:neo_calendar/data/providers.dart';
import 'package:neo_calendar/features/addons/ai/ai_models.dart';
import 'package:neo_calendar/features/addons/ai/ai_providers.dart';
import 'package:neo_calendar/features/addons/ai/ai_service.dart';
import 'package:neo_calendar/features/addons/ai/billing_service.dart';
import 'package:neo_calendar/features/import/legacy_import.dart';
import 'package:neo_calendar/features/startup_error.dart';
import 'package:purchases_flutter/purchases_flutter.dart' hide Period;

/// 通信できないときの Firestore：書き込みは端末には入るが、「サーバーに届いた」が返ってこない。
class OfflineFirestore extends FakeFirebaseFirestore {
  @override
  WriteBatch batch() => _HangingBatch(super.batch());
}

class _HangingBatch implements WriteBatch {
  _HangingBatch(this._inner);
  final WriteBatch _inner;

  @override
  Future<void> commit() async {
    await _inner.commit();
    await Completer<void>().future;
  }

  @override
  void delete(DocumentReference document) => _inner.delete(document);

  @override
  void set<T>(DocumentReference<T> document, T data, [SetOptions? options]) =>
      _inner.set(document, data, options);

  @override
  void update<T>(DocumentReference<T> document, T data) =>
      _inner.update(document, data);
}

/// 返事を [gate] まで待たせる AI。
class SlowAiService extends DemoAiService {
  SlowAiService({
    required super.getBlocks,
    required super.now,
    required super.newId,
    required super.store,
    super.plan,
  });
  final gate = Completer<void>();

  @override
  Future<AiChatResult> chat({
    required String message,
    required AiMode mode,
    required AiTone tone,
    AiInterrupt? interrupt,
    AiInterrupt prefs = const AiInterrupt(),
    bool forceAi = false,
  }) async {
    final r = await super.chat(
      message: message,
      mode: mode,
      tone: tone,
      interrupt: interrupt,
      prefs: prefs,
    );
    await gate.future;
    return r;
  }
}

void main() {
  setUpAll(() => initializeDateFormatting('ja'));

  final day = DateTime(2026, 12, 1);
  Block block(String id, {DateTime? start, Duration? length}) {
    final s = start ?? DateTime(2026, 12, 1, 10);
    return Block(
      id: id,
      title: id,
      start: s,
      end: s.add(length ?? const Duration(hours: 1)),
    );
  }

  group('保存（Firestore）', () {
    test('通信できなくても、保存は終わり、元に戻せる', () async {
      final db = OfflineFirestore();
      final repo = FirestoreRepository(
        uid: 'u1',
        firestore: db,
        wait: const Duration(milliseconds: 50),
      );
      final undo = await repo
          .apply(ChangeSet(upsertBlocks: [block('a')]))
          .timeout(const Duration(seconds: 2));
      expect(await repo.getBlocks(day, DateTime(2026, 12, 2)), hasLength(1));
      await repo.apply(undo).timeout(const Duration(seconds: 2));
      expect(await repo.getBlocks(day, DateTime(2026, 12, 2)), isEmpty);
    });

    test('500件を超える変更も、分けて保存する', () async {
      final repo = FirestoreRepository(
        uid: 'u1',
        firestore: FakeFirebaseFirestore(),
      );
      final undo = await repo.apply(
        ChangeSet(upsertBlocks: [for (var i = 0; i < 1001; i++) block('b$i')]),
      );
      expect(await repo.getBlocks(day, DateTime(2026, 12, 2)), hasLength(1001));
      await repo.apply(undo);
      expect(await repo.getBlocks(day, DateTime(2026, 12, 2)), isEmpty);
    });

    test('壊れた予定が1件あっても、ほかの予定は出る。知らない種類はふつうの予定として読む', () async {
      final db = FakeFirebaseFirestore();
      final repo = FirestoreRepository(uid: 'u1', firestore: db);
      await repo.apply(ChangeSet(upsertBlocks: [block('ok')]));
      final col = db.collection('users/u1/blocks');
      await col.doc('broken').set({'title': 'x', 'start': day, 'end': 'bad'});
      await col.doc('future').set({
        ...block('future').toMap(),
        'kind': 'someday',
        'status': 'unknown',
      });
      final list = await repo.watchBlocks(day, DateTime(2026, 12, 2)).first;
      expect(list.map((b) => b.id), unorderedEquals(['ok', 'future']));
      expect(list.firstWhere((b) => b.id == 'future').kind, BlockKind.flex);
    });

    test('何日も続く予定は、途中の日にも出る', () async {
      final repo = FirestoreRepository(
        uid: 'u1',
        firestore: FakeFirebaseFirestore(),
      );
      await repo.apply(
        ChangeSet(
          upsertBlocks: [
            block(
              '学会',
              start: DateTime(2026, 12, 1, 9),
              length: const Duration(days: 4, hours: 8),
            ),
          ],
        ),
      );
      for (var d = 1; d <= 5; d++) {
        final list = await repo.getBlocks(
          DateTime(2026, 12, d),
          DateTime(2026, 12, d + 1),
        );
        expect(list, hasLength(1), reason: '12/$d');
      }
    });
  });

  group('プランの変更で二重に請求しない', () {
    const mini = 'neocalendar_mini_monthly';
    const plus = 'neocalendar_ai_plus_monthly';
    StoreProductChangeInfo? change(
      AiPlan plan,
      String id,
      List<ActiveSubscription> active, {
      bool android = true,
    }) => planChangeFor(
      plan: plan,
      productId: id,
      active: active,
      android: android,
    );

    test('Android：前のプランから切り替える（上げるときはすぐ、下げるときは次の更新日から）', () {
      expect(change(AiPlan.plus, '$plus:monthly', const []), isNull);
      final up = change(AiPlan.plus, '$plus:monthly', const [
        (productId: '$mini:monthly', store: Store.playStore, willRenew: true),
      ])!;
      expect(up.oldProductIdentifier, mini);
      expect(up.replacementMode, StoreReplacementMode.chargeProratedPrice);
      final down = change(AiPlan.mini, '$mini:monthly', const [
        (productId: plus, store: Store.playStore, willRenew: true),
      ])!;
      expect(down.oldProductIdentifier, plus);
      expect(down.replacementMode, StoreReplacementMode.deferred);
    });

    test('iPhone は App Store が切り替えるので、何も渡さない', () {
      expect(
        change(AiPlan.plus, plus, const [
          (productId: mini, store: Store.appStore, willRenew: true),
        ], android: false),
        isNull,
      );
    });

    test('もう一方のストアで加入しているときは断る。解約済みなら買える', () {
      expect(
        () => change(AiPlan.plus, plus, const [
          (productId: mini, store: Store.appStore, willRenew: true),
        ]),
        throwsA(isA<BillingException>()),
      );
      expect(
        () => change(AiPlan.plus, plus, const [
          (productId: mini, store: Store.playStore, willRenew: true),
        ], android: false),
        throwsA(isA<BillingException>()),
      );
      expect(
        change(AiPlan.plus, plus, const [
          (productId: mini, store: Store.appStore, willRenew: false),
        ]),
        isNull,
      );
    });
  });

  testWidgets('AIの返事を待つあいだに画面を閉じても、変更は予定に入る', (tester) async {
    final now = DateTime(2026, 12, 1, 10, 40);
    tester.view.physicalSize = const Size(1179, 2556);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final repo = MemoryRepository();
    var seq = 0;
    await seedDemoData(repo, now: now, newId: () => 'seed${seq++}');
    await repo.setAddonEnabled(aiAddonId, true);
    await repo.setAddonConfig(aiAddonId, {'consent': true});
    late SlowAiService ai;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          demoModeProvider.overrideWithValue(true),
          clockProvider.overrideWithValue(() => now),
          memoryRepositoryProvider.overrideWithValue(repo),
          demoAiServiceProvider.overrideWith(
            (ref) => ai = SlowAiService(
              getBlocks: repo.getBlocks,
              now: () => now,
              newId: () => 'ai${seq++}',
              store: ref.read(demoAiStoreProvider),
              plan: AiPlan.plus,
            ),
          ),
        ],
        child: const NeoCalendarApp(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('追加'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('AIに頼む'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('ai-input')), '論文を読む60分');
    await tester.tap(find.byKey(const ValueKey('ai-send')));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byType(BackButton));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(find.byKey(const ValueKey('ai-input')), findsNothing);

    ai.gate.complete();
    await tester.pumpAndSettle();
    final added = (await repo.getBlocks(
      day,
      DateTime(2026, 12, 2),
    )).where((b) => b.addonId == aiAddonId);
    expect(added.single.title, '論文を読む');
    expect(find.textContaining('AIが予定を変えました'), findsOneWidget);
  });

  test('.ics：通知（VALARM）の説明を予定に混ぜない。くり返しの予定を数える', () {
    final b = parseImportFile('a.ics', '''
BEGIN:VCALENDAR
VERSION:2.0
BEGIN:VEVENT
UID:1
DTSTART:20261203T130000
BEGIN:VALARM
TRIGGER:-PT10M
DURATION:PT5M
DESCRIPTION:通知の文
END:VALARM
SUMMARY:ゼミ
RRULE:FREQ=WEEKLY
END:VEVENT
END:VCALENDAR
''', now: day);
    expect(b.blocks.single.title, 'ゼミ');
    expect(b.blocks.single.note, isEmpty);
    expect(b.blocks.single.duration, const Duration(hours: 1));
    expect(b.recurring, 1);
  });

  testWidgets('サーバーにつなげず始められないときは、やり直せる画面を出す', (tester) async {
    var retried = 0;
    await tester.pumpWidget(StartupErrorApp(onRetry: () => retried++));
    expect(find.text('ラボカレを開けませんでした'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('startup-retry')));
    expect(retried, 1);
  });
}
