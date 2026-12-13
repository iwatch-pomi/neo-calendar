import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:neo_calendar/app.dart';
import 'package:neo_calendar/core/settings.dart';
import 'package:neo_calendar/data/change_set.dart';
import 'package:neo_calendar/data/memory_repository.dart';
import 'package:neo_calendar/data/models.dart';
import 'package:neo_calendar/data/providers.dart';
import 'package:neo_calendar/features/addons/google_calendar/google_calendar_sync.dart';
import 'package:neo_calendar/features/addons/routine/routine_logic.dart';
import 'package:neo_calendar/features/home_shell.dart';
import 'package:neo_calendar/features/notifications/notification_planner.dart';
import 'package:neo_calendar/features/notifications/notification_service.dart';
import 'package:neo_calendar/features/notifications/notification_settings.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/timezone.dart' as tz;

class FakeNotificationService implements NotificationService {
  NotificationPermission answer = NotificationPermission.granted;
  int requests = 0;
  int cancels = 0;
  List<PlannedNotification>? scheduled;
  final tapController = StreamController<String>.broadcast();

  @override
  Future<NotificationPermission> requestPermission() async {
    requests++;
    return answer;
  }

  @override
  Future<NotificationPermission> permission() async => answer;

  @override
  Future<void> replaceAll(List<PlannedNotification> notifications) async =>
      scheduled = notifications;

  @override
  Future<void> cancelAll() async {
    cancels++;
    scheduled = const [];
  }

  @override
  Stream<String> get taps => tapController.stream;

  @override
  Future<void> openSystemSettings() async {}
}

void main() {
  final now = DateTime(2026, 12, 1, 10, 40);
  DateTime t(int h, [int m = 0, int day = 1]) => DateTime(2026, 12, day, h, m);

  Block block(
    String id,
    DateTime start, {
    BlockKind kind = BlockKind.fixed,
    String? addonId,
    String? externalId,
    BlockStatus status = BlockStatus.planned,
  }) => Block(
    id: id,
    title: id,
    start: start,
    end: start.add(const Duration(hours: 1)),
    kind: kind,
    addonId: addonId,
    externalId: externalId,
    status: status,
  );

  const allOn = NotificationSettings(
    enabled: true,
    categories: {
      NotifyCategory.fixed: CategoryNotify(enabled: true, offsets: [10]),
      NotifyCategory.flex: CategoryNotify(enabled: true, offsets: [0]),
      NotifyCategory.google: CategoryNotify(enabled: true, offsets: [30]),
      NotifyCategory.routine: CategoryNotify(enabled: true, offsets: [5, 60]),
    },
  );

  group('設定', () {
    test('予定の種類を見分ける', () {
      expect(notifyCategoryOf(block('a', t(12))), NotifyCategory.fixed);
      expect(
        notifyCategoryOf(block('b', t(12), kind: BlockKind.flex)),
        NotifyCategory.flex,
      );
      expect(
        notifyCategoryOf(
          block('c', t(12), addonId: googleCalendarAddonId, externalId: 'g1'),
        ),
        NotifyCategory.google,
      );
      // ずらせるルーティンも「ルーティン」
      expect(
        notifyCategoryOf(
          block('d', t(12), kind: BlockKind.flex, addonId: routineAddonId),
        ),
        NotifyCategory.routine,
      );
    });

    test('タイミングの表示', () {
      expect(offsetLabel(0), '予定の時刻');
      expect(offsetLabel(5), '5分前');
      expect(offsetLabel(60), '1時間前');
      expect(offsetLabel(90), '1時間30分前');
      expect(offsetLabel(1440), '1日前');
      expect(offsetLabel(2880), '2日前');
    });

    test('保存して読み戻せる。タイミングは並べ替え・重複と範囲外を除く', () {
      final s = allOn.withCategory(
        NotifyCategory.fixed,
        const CategoryNotify(
          enabled: true,
          offsets: [],
        ).copyWith(offsets: [60, 10, 10, -5, 99999, 0]),
      );
      expect(s.of(NotifyCategory.fixed).offsets, [0, 10, 60]);
      expect(NotificationSettings.fromJson(s.toJson()), s);
      // 壊れたデータは既定値
      expect(NotificationSettings.fromJson('x'), const NotificationSettings());
      expect(const NotificationSettings().enabled, isFalse);
      expect(
        const NotificationSettings().of(NotifyCategory.google).enabled,
        isFalse,
      );
    });
  });

  group('通知の予定', () {
    test('種類ごとのタイミングで、早い順に並べる', () {
      final plan = planNotifications(
        blocks: [
          block('会議', t(13)),
          block('レポート', t(11), kind: BlockKind.flex),
          block('歯医者', t(18), addonId: googleCalendarAddonId, externalId: 'g'),
          block('ゼミ', t(16), addonId: routineAddonId),
        ],
        settings: allOn,
        now: now,
      );
      expect(
        [for (final n in plan) (n.title, n.fireAt)],
        [
          ('レポート', t(11)),
          ('会議', t(12, 50)),
          ('ゼミ', t(15)),
          ('ゼミ', t(15, 55)),
          ('歯医者', t(17, 30)),
        ],
      );
      expect(plan.first.body, '今から · 11:00–12:00');
      expect(plan[1].body, '10分後に始まります · 13:00–14:00');
      expect(plan.first.payload, '2026-12-01');
      expect(dayFromPayload(plan.first.payload), DateTime(2026, 12, 1));
    });

    test('オフの種類・完了や開始済みの予定・過ぎた時刻は通知しない', () {
      final settings = allOn.withCategory(
        NotifyCategory.flex,
        const CategoryNotify(enabled: false, offsets: [0]),
      );
      final plan = planNotifications(
        blocks: [
          block('ずらせる', t(12), kind: BlockKind.flex),
          block('完了', t(12), status: BlockStatus.done),
          block('開始済み', t(12), status: BlockStatus.doing),
          block('もうすぐ', t(10, 45)), // 10分前は 10:35 で過ぎている
          block('あと', t(11)),
        ],
        settings: settings,
        now: now,
      );
      expect(plan.map((n) => n.title), ['あと']);
    });

    test('全体がオフなら何も通知しない。上限で切る', () {
      final blocks = [
        for (var i = 0; i < 100; i++) block('$i', t(11, 0, 2 + i ~/ 20)),
      ];
      expect(
        planNotifications(
          blocks: blocks,
          settings: allOn.copyWith(enabled: false),
          now: now,
        ),
        isEmpty,
      );
      expect(
        planNotifications(blocks: blocks, settings: allOn, now: now),
        hasLength(maxScheduledNotifications),
      );
    });

    test('前の日の通知は「明日」と書く', () {
      final settings = allOn.withCategory(
        NotifyCategory.fixed,
        const CategoryNotify(enabled: true, offsets: [1440]),
      );
      final plan = planNotifications(
        blocks: [block('授業', t(9, 0, 3))],
        settings: settings,
        now: now,
      );
      expect(plan.single.fireAt, t(9, 0, 2));
      expect(plan.single.body, '1日後に始まります · 明日 9:00–10:00');
    });

    test('通知の時刻は UTC にしても同じ瞬間', () {
      final at = t(12, 50);
      final zoned = tz.TZDateTime.from(at.toUtc(), tz.UTC);
      expect(zoned.millisecondsSinceEpoch, at.millisecondsSinceEpoch);
    });
  });

  group('予定ごとの通知', () {
    test('予定ごとの設定は、種類の設定より優先する', () {
      final settings = allOn.withCategory(
        NotifyCategory.flex,
        const CategoryNotify(enabled: false, offsets: [0]),
      );
      final plan = planNotifications(
        blocks: [
          // 種類はオフでも、この予定だけ 30分前・5分前
          block(
            'レポート',
            t(15),
            kind: BlockKind.flex,
          ).copyWith(notifyOffsets: [30, 5, 30]),
          // 種類はオン（10分前）でも、この予定は通知しない
          block('会議', t(13)).copyWith(notifyOffsets: const []),
          block('いつもどおり', t(14)),
        ],
        settings: settings,
        now: now,
      );
      expect(
        [for (final n in plan) (n.title, n.fireAt)],
        [('いつもどおり', t(13, 50)), ('レポート', t(14, 30)), ('レポート', t(14, 55))],
      );
      // 全体がオフなら、予定ごとの設定があっても通知しない
      expect(
        planNotifications(
          blocks: [
            block('a', t(15)).copyWith(notifyOffsets: [10]),
          ],
          settings: allOn.copyWith(enabled: false),
          now: now,
        ),
        isEmpty,
      );
    });

    test('予定に保存して読み戻せる。「いつもどおり」に戻せる', () {
      final b = block('a', t(15)).copyWith(notifyOffsets: [10, 60]);
      final back = Block.fromMap(b.id, b.toMap());
      expect(back.notifyOffsets, [10, 60]);
      expect(back, b);
      expect(b, isNot(block('a', t(15))));
      expect(b.copyWith(clearNotifyOffsets: true).notifyOffsets, isNull);
      expect(b.movedBy(const Duration(minutes: 15)).notifyOffsets, [10, 60]);
      expect(
        Block.fromMap('x', block('x', t(15)).toMap()).notifyOffsets,
        isNull,
      );
      expect(
        Block.fromMap('x', {
          ...block('x', t(15)).toMap(),
          'notifyOffsets': <Object?>[],
        }).notifyOffsets,
        isEmpty,
      );
    });

    test('ルーティンごとの通知は、そのルーティンの予定に付く', () {
      final r = Routine(
        id: 'r1',
        title: 'ゼミ',
        weekdays: const {DateTime.wednesday},
        startMin: 16 * 60,
        endMin: 17 * 60,
        startDate: DateTime(2026, 10, 1),
        notifyOffsets: const [30],
      );
      expect(r.blockOn(DateTime(2026, 12, 2)).notifyOffsets, [30]);
      final back = routinesFromConfig(routinesToConfig([r])).single;
      expect(back.notifyOffsets, [30]);
      expect(back.copyWith(clearNotifyOffsets: true).notifyOffsets, isNull);
      // 変えると、これからの予定にも反映する
      final existing = [r.blockOn(DateTime(2026, 12, 2))];
      final (changes, _) = rebuildRoutine(
        r.copyWith(notifyOffsets: const []),
        existing,
        now,
      );
      expect(
        changes.upsertBlocks
            .firstWhere((b) => b.id == existing.single.id)
            .notifyOffsets,
        isEmpty,
      );
    });
  });

  group('画面', () {
    setUpAll(() => initializeDateFormatting('ja'));

    late FakeNotificationService service;
    late MemoryRepository repo;

    Future<ProviderContainer> pump(WidgetTester tester) async {
      tester.view.physicalSize = const Size(1179, 2556);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      service = FakeNotificationService();
      repo = MemoryRepository();
      await repo.apply(
        ChangeSet(
          upsertBlocks: [
            block('研究室ミーティング', t(13)),
            block('レポート', t(15), kind: BlockKind.flex),
            block(
              '歯医者',
              t(18),
              addonId: googleCalendarAddonId,
              externalId: 'g',
            ),
          ],
        ),
      );
      final container = ProviderContainer(
        overrides: [
          demoModeProvider.overrideWithValue(true),
          clockProvider.overrideWithValue(() => now),
          memoryRepositoryProvider.overrideWithValue(repo),
          sharedPreferencesProvider.overrideWithValue(prefs),
          notificationServiceProvider.overrideWithValue(service),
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

    Future<void> settle(WidgetTester tester) async {
      await tester.pumpAndSettle();
      // 予約は少し待ってからまとめて行う
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();
    }

    testWidgets('通知をオンにすると許可を求め、種類ごとのタイミングで予約する', (tester) async {
      final container = await pump(tester);
      // 最初はオフで、何も予約しない
      expect(service.scheduled, isNull);

      await tester.tap(find.text('設定'));
      await tester.pumpAndSettle();
      expect(find.text('オフ'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('settings-notifications')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('notify-enabled')));
      await settle(tester);
      expect(service.requests, 1);
      expect(container.read(notificationSettingsProvider).enabled, isTrue);
      // 既定：ずらせない 10分前・ずらせる 予定の時刻・Google はオフ
      expect(
        [for (final n in service.scheduled!) (n.title, n.fireAt)],
        [('研究室ミーティング', t(12, 50)), ('レポート', t(15))],
      );

      // Google をオンにして、30分前を追加する（10分前と2つ）
      await tester.tap(find.byKey(const ValueKey('notify-google-switch')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('notify-google-add')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('notify-preset-30')));
      await settle(tester);
      expect(
        container.read(notificationSettingsProvider).of(NotifyCategory.google),
        const CategoryNotify(enabled: true, offsets: [10, 30]),
      );
      expect(
        service.scheduled!.where((n) => n.title == '歯医者').map((n) => n.fireAt),
        [t(17, 30), t(17, 50)],
      );

      // ずらせない予定に「自分で入力」で 2時間前を追加し、10分前を消す
      await tester.tap(find.byKey(const ValueKey('notify-fixed-add')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('notify-custom-amount')),
        '2',
      );
      await tester.tap(find.text('時間前'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('notify-custom-add')));
      await tester.pumpAndSettle();
      await tester.tap(
        find
            .descendant(
              of: find.byKey(const ValueKey('notify-fixed-10')),
              matching: find.byType(Icon),
            )
            .last,
      );
      await settle(tester);
      expect(
        container.read(notificationSettingsProvider).of(NotifyCategory.fixed),
        const CategoryNotify(enabled: true, offsets: [120]),
      );
      expect(
        service.scheduled!
            .where((n) => n.title == '研究室ミーティング')
            .map((n) => n.fireAt),
        [t(11)],
      );

      // 予定をずらすと、通知もずれる
      final meeting = (await repo.getBlocks(
        t(0),
        t(23),
      )).firstWhere((b) => b.title == '研究室ミーティング');
      await repo.apply(
        ChangeSet(
          upsertBlocks: [meeting.copyWith(start: t(14), end: t(15))],
        ),
      );
      await settle(tester);
      expect(
        service.scheduled!
            .where((n) => n.title == '研究室ミーティング')
            .map((n) => n.fireAt),
        [t(12)],
      );

      // オフにすると、予約を取り消す
      await tester.tap(find.byKey(const ValueKey('notify-enabled')));
      await settle(tester);
      expect(service.cancels, greaterThan(0));
      expect(service.scheduled, isEmpty);
    });

    testWidgets('予定の編集画面で、この予定だけの通知を決められる', (tester) async {
      final container = await pump(tester);
      await container
          .read(notificationSettingsProvider.notifier)
          .setEnabled(true);
      await settle(tester);

      await tester.tap(find.text('レポート'));
      await tester.pumpAndSettle();
      expect(find.text('いつもどおり（予定の時刻）'), findsOneWidget);
      await tester.ensureVisible(find.byKey(const ValueKey('event-notify')));
      await tester.tap(find.byKey(const ValueKey('event-notify')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('event-notify-custom')));
      await tester.pumpAndSettle();
      // 「この予定だけ」にすると、まず 10分前が入る。30分前を足す
      expect(find.byKey(const ValueKey('event-notify-10')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('event-notify-add')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('notify-preset-30')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('event-notify-done')));
      await tester.pumpAndSettle();
      expect(find.text('この予定だけ：10分前・30分前'), findsOneWidget);
      await tester.tap(find.text('保存'));
      await settle(tester);

      Future<Block> report() async => (await repo.getBlocks(
        t(0),
        t(23),
      )).firstWhere((b) => b.title == 'レポート');
      expect((await report()).notifyOffsets, [10, 30]);
      expect(
        service.scheduled!.where((n) => n.title == 'レポート').map((n) => n.fireAt),
        [t(14, 30), t(14, 50)],
      );

      // 「通知しない」にすると、この予定の通知はなくなる
      await tester.tap(find.text('レポート'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const ValueKey('event-notify')));
      await tester.tap(find.byKey(const ValueKey('event-notify')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('event-notify-off')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('event-notify-done')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('保存'));
      await settle(tester);
      expect((await report()).notifyOffsets, isEmpty);
      expect(service.scheduled!.where((n) => n.title == 'レポート'), isEmpty);

      // 「いつもどおり」に戻す
      await tester.tap(find.text('レポート'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const ValueKey('event-notify')));
      await tester.tap(find.byKey(const ValueKey('event-notify')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('event-notify-usual')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('event-notify-done')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('保存'));
      await settle(tester);
      expect((await report()).notifyOffsets, isNull);
      expect(
        service.scheduled!.where((n) => n.title == 'レポート').map((n) => n.fireAt),
        [t(15)],
      );
    });

    testWidgets('通知を押すと、その日のホームを開く', (tester) async {
      final container = await pump(tester);
      await container
          .read(notificationSettingsProvider.notifier)
          .setEnabled(true);
      await settle(tester);
      container.read(homeTabProvider.notifier).set(HomeTab.settings);
      await tester.pumpAndSettle();
      service.tapController.add('2026-12-05');
      await tester.pumpAndSettle();
      expect(container.read(homeTabProvider), HomeTab.home);
      expect(container.read(selectedDayProvider), DateTime(2026, 12, 5));
    });
  });
}
