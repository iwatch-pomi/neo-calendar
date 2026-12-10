import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:neo_calendar/app.dart';
import 'package:neo_calendar/data/demo_seed.dart';
import 'package:neo_calendar/data/memory_repository.dart';
import 'package:neo_calendar/data/providers.dart';
import 'package:neo_calendar/features/addons/addon_request.dart';
import 'package:neo_calendar/features/addons/addons_screen.dart';

void main() {
  setUpAll(() => initializeDateFormatting('ja'));

  group('要望の中身', () {
    test('一言は必須で60文字まで。前後の空白を除き、場面は決まった順にそろえる', () {
      expect(const AddonRequest(title: '  ').problem, isNotNull);
      expect(AddonRequest(title: 'あ' * 61).problem, isNotNull);
      expect(
        AddonRequest(title: 'シフト表', detail: 'あ' * 1001).problem,
        isNotNull,
      );
      final r = const AddonRequest(
        title: ' シフト表の取り込み ',
        detail: ' 写真から ',
        scenes: ['日常', '研究・実験', '知らない場面'],
      ).normalized();
      expect(r.problem, isNull);
      expect(r.title, 'シフト表の取り込み');
      expect(r.detail, '写真から');
      expect(r.scenes, ['研究・実験', '日常']);
    });

    test('Firestore には本人の ID と一緒に addonRequests へ書く', () async {
      final db = FakeFirebaseFirestore();
      await FirestoreAddonRequestService(
        uid: 'u1',
        db: db,
      ).submit(const AddonRequest(title: 'シフト表の取り込み', scenes: ['仕事']));
      final docs = (await db.collection('addonRequests').get()).docs;
      expect(docs, hasLength(1));
      expect(docs.single.data(), containsPair('uid', 'u1'));
      expect(docs.single.data(), containsPair('title', 'シフト表の取り込み'));
      expect(docs.single.data()['scenes'], ['仕事']);
      expect(docs.single.data().keys.toSet(), {
        'uid',
        'title',
        'detail',
        'scenes',
        'platform',
        'createdAt',
      });
    });
  });

  testWidgets('「他のアドオンを探す」から、ほしいアドオンを送れる', (tester) async {
    tester.view.physicalSize = const Size(1179, 2556);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final now = DateTime(2026, 12, 1, 10, 40);
    final repo = MemoryRepository();
    var seq = 0;
    await seedDemoData(repo, now: now, newId: () => 'seed${seq++}');
    final requests = MemoryAddonRequestService();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          demoModeProvider.overrideWithValue(true),
          clockProvider.overrideWithValue(() => now),
          memoryRepositoryProvider.overrideWithValue(repo),
          demoAddonRequestServiceProvider.overrideWithValue(requests),
        ],
        child: const NeoCalendarApp(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('アドオン'));
    await tester.pumpAndSettle();
    final more = find.byKey(const ValueKey('addon-more'));
    await tester.scrollUntilVisible(
      more,
      300,
      scrollable: find.descendant(
        of: find.byType(AddonsScreen),
        matching: find.byWidgetPredicate(
          (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
        ),
      ),
    );
    await tester.tap(more);
    await tester.pumpAndSettle();

    // 一言を書くまでは送れない
    final send = find.byKey(const ValueKey('addon-request-send'));
    expect(tester.widget<ButtonStyleButton>(send).onPressed, isNull);

    await tester.enterText(
      find.byKey(const ValueKey('addon-request-title')),
      'バイトのシフト表から予定を入れたい',
    );
    await tester.tap(find.text('仕事'));
    await tester.enterText(
      find.byKey(const ValueKey('addon-request-detail')),
      '月ごとのシフトを写真で撮って取り込みたい',
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(send);
    await tester.tap(send);
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('addon-request-thanks')), findsOneWidget);
    expect(requests.sent, hasLength(1));
    expect(requests.sent.single.title, 'バイトのシフト表から予定を入れたい');
    expect(requests.sent.single.scenes, ['仕事']);
    expect(requests.sent.single.detail, '月ごとのシフトを写真で撮って取り込みたい');

    // もう1件送るときは空の入力欄に戻る
    await tester.tap(find.text('もう1件送る'));
    await tester.pumpAndSettle();
    final title = tester.widget<TextField>(
      find.byKey(const ValueKey('addon-request-title')),
    );
    expect(title.controller!.text, isEmpty);
  });
}
