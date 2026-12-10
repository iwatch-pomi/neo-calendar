import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:neo_calendar/data/change_set.dart';
import 'package:neo_calendar/data/memory_repository.dart';
import 'package:neo_calendar/data/models.dart';
import 'package:neo_calendar/data/providers.dart';
import 'package:neo_calendar/features/addons/ai/ai_models.dart';
import 'package:neo_calendar/features/addons/ai/ai_providers.dart';
import 'package:neo_calendar/features/addons/google_calendar/google_calendar_controller.dart';
import 'package:neo_calendar/features/addons/google_calendar/google_calendar_remote.dart';
import 'package:neo_calendar/features/addons/google_calendar/google_calendar_sync.dart';
import 'package:neo_calendar/features/calendar/calendar_actions.dart';

DateTime t(int h, [int m = 0, int day = 1]) => DateTime(2026, 12, day, h, m);

GEvent ev(
  String id,
  DateTime s,
  DateTime e, {
  String cal = 'me',
  String title = '会議',
}) => GEvent(id: id, calendarId: cal, title: title, start: s, end: e);

/// テスト用の偽の Googleカレンダー。
class FakeRemote implements GoogleCalendarRemote {
  final Map<String, List<GEvent>> events = {};
  final List<String> calls = [];

  @override
  Future<List<GCalendar>> listCalendars() async => [
    const GCalendar(id: 'me', name: 'メイン', primary: true),
  ];

  @override
  Future<List<GEvent>> listEvents(
    String calendarId,
    DateTime from,
    DateTime to,
  ) async => events[calendarId] ?? const [];

  @override
  Future<void> updateEvent(
    String calendarId,
    String eventId, {
    required String title,
    required DateTime start,
    required DateTime end,
    required String description,
  }) async {
    calls.add(
      'update $calendarId/$eventId $title ${start.hour}:${start.minute}',
    );
  }

  @override
  Future<void> deleteEvent(String calendarId, String eventId) async {
    calls.add('delete $calendarId/$eventId');
  }
}

void main() {
  group('Google の予定の読み取り', () {
    test('時間指定の予定は取り込み、終日・削除済みの予定は除く', () {
      final timed = HttpGoogleCalendarRemote.parseEvent('me', {
        'id': 'a',
        'status': 'confirmed',
        'summary': 'ゼミ',
        'start': {'dateTime': '2026-12-01T10:00:00+09:00'},
        'end': {'dateTime': '2026-12-01T11:30:00+09:00'},
      });
      expect(timed!.title, 'ゼミ');
      expect(timed.end.difference(timed.start), const Duration(minutes: 90));
      expect(timed.start.isUtc, isFalse);

      expect(
        HttpGoogleCalendarRemote.parseEvent('me', {
          'id': 'b',
          'start': {'date': '2026-12-01'},
          'end': {'date': '2026-12-02'},
        }),
        isNull,
      );
      expect(
        HttpGoogleCalendarRemote.parseEvent('me', {
          'id': 'c',
          'status': 'cancelled',
        }),
        isNull,
      );
    });

    test('一覧はページをたどって全件読み、更新は PATCH で予定を復活させる', () async {
      final requests = <http.Request>[];
      final client = MockClient((req) async {
        requests.add(req);
        if (req.method == 'GET') {
          final page = req.url.queryParameters['pageToken'];
          return http.Response(
            jsonEncode({
              'items': [
                {
                  'id': page == null ? 'e1' : 'e2',
                  'summary': 'x',
                  'start': {'dateTime': '2026-12-01T10:00:00Z'},
                  'end': {'dateTime': '2026-12-01T11:00:00Z'},
                },
              ],
              if (page == null) 'nextPageToken': 'p2',
            }),
            200,
          );
        }
        if (req.method == 'PATCH') return http.Response('{}', 200);
        if (req.method == 'DELETE') return http.Response('', 410);
        return http.Response('', 500);
      });
      final remote = HttpGoogleCalendarRemote(
        accessToken: () async => 'token',
        client: client,
      );
      final list = await remote.listEvents('me@example.com', t(0), t(0, 0, 2));
      expect(list.map((e) => e.id), ['e1', 'e2']);
      expect(requests.first.headers['Authorization'], 'Bearer token');

      await remote.updateEvent(
        'me@example.com',
        'e1',
        title: '新しい名前',
        start: t(10),
        end: t(11),
        description: '',
      );
      final body = jsonDecode(requests.last.body) as Map<String, dynamic>;
      expect(requests.last.method, 'PATCH');
      expect(body['summary'], '新しい名前');
      expect(body['status'], 'confirmed');

      // 既に消えている予定の削除（410）はエラーにしない
      await remote.deleteEvent('me@example.com', 'e1');
    });

    test('閲覧のみのカレンダーへの書き込みは forbidden として失敗する', () async {
      final remote = HttpGoogleCalendarRemote(
        accessToken: () async => 'token',
        client: MockClient(
          (_) async => http.Response(
            jsonEncode({
              'error': {'message': 'Forbidden'},
            }),
            403,
          ),
        ),
      );
      expect(
        () => remote.deleteEvent('cal', 'e1'),
        throwsA(
          isA<GoogleCalendarException>().having(
            (e) => e.forbidden,
            'forbidden',
            isTrue,
          ),
        ),
      );
    });
  });

  group('取り込みの差分', () {
    test('新しい予定は「ずらせない予定」として追加され、IDは端末をまたいで同じ', () {
      final changes = planGoogleSync(
        existing: const [],
        events: {
          'me': [ev('e1', t(10), t(11))],
        },
        selected: {'me'},
      );
      final b = changes.upsertBlocks.single;
      expect(b.kind, BlockKind.fixed);
      expect(b.addonId, googleCalendarAddonId);
      expect(b.externalId, 'e1');
      expect(b.id, googleBlockId('me', 'e1'));
    });

    test('Google 側で変わった予定は更新し、完了などの状態は残す', () {
      final local = Block(
        id: googleBlockId('me', 'e1'),
        title: '会議',
        start: t(10),
        end: t(11),
        kind: BlockKind.fixed,
        status: BlockStatus.done,
        addonId: googleCalendarAddonId,
        externalId: 'e1',
        externalCalendarId: 'me',
      );
      final changes = planGoogleSync(
        existing: [local],
        events: {
          'me': [ev('e1', t(13), t(14), title: '会議（変更）')],
        },
        selected: {'me'},
      );
      final b = changes.upsertBlocks.single;
      expect(b.start, t(13));
      expect(b.title, '会議（変更）');
      expect(b.status, BlockStatus.done);
    });

    test('Google から消えた予定と、選択を外したカレンダーの予定は消す。読めなかったカレンダーは触らない', () {
      Block local(String cal, String id) => Block(
        id: googleBlockId(cal, id),
        title: id,
        start: t(10),
        end: t(11),
        kind: BlockKind.fixed,
        addonId: googleCalendarAddonId,
        externalId: id,
        externalCalendarId: cal,
      );
      final changes = planGoogleSync(
        existing: [local('me', 'gone'), local('old', 'x'), local('work', 'y')],
        events: {'me': const []},
        selected: {'me', 'work'},
      );
      expect(changes.deleteBlockIds, [
        googleBlockId('me', 'gone'),
        googleBlockId('old', 'x'),
      ]);
    });
  });

  group('NeoCalendar での変更を Google に反映', () {
    late MemoryRepository repo;
    late FakeRemote remote;
    late ProviderContainer container;

    /// デモの AI サービスのプランを変える（Googleカレンダー連携はミニ以上）。
    Future<void> setPlan(AiPlan plan) async {
      container.read(demoAiServiceProvider).plan = plan;
      container.invalidate(aiStatusProvider);
      await container.read(aiStatusProvider.future);
    }

    setUp(() async {
      repo = MemoryRepository();
      remote = FakeRemote()
        ..events['me'] = [ev('e1', t(10), t(11), title: '定例会議')];
      await repo.setAddonEnabled(googleCalendarAddonId, true);
      await repo.setAddonConfig(googleCalendarAddonId, {
        'account': 'me@example.com',
        'calendars': ['me'],
      });
      container = ProviderContainer(
        overrides: [
          demoModeProvider.overrideWithValue(true),
          memoryRepositoryProvider.overrideWithValue(repo),
          clockProvider.overrideWithValue(() => t(9)),
          googleCalendarSupportedProvider.overrideWithValue(true),
          googleCalendarRemoteProvider.overrideWithValue(remote),
        ],
      );
      container.listen(addonConfigProvider, (_, _) {});
      container.listen(addonEnabledProvider, (_, _) {});
      container.listen(aiStatusProvider, (_, _) {});
      await container.read(addonConfigProvider.future);
      await container.read(addonEnabledProvider.future);
      await setPlan(AiPlan.mini);
    });

    tearDown(() => container.dispose());

    Future<Block> imported() async =>
        (await repo.getBlocks(t(0), t(0, 0, 2))).single;

    test('同期で取り込み、移動・削除・元に戻すを Google に送る', () async {
      final controller = container.read(googleCalendarControllerProvider);
      expect(controller.active, isTrue);
      expect(await controller.syncNow(), 1);
      final b = await imported();
      expect(b.title, '定例会議');
      expect(b.isFixed, isTrue);

      final actions = container.read(calendarActionsProvider);
      // 時間を変える → Google に更新を送る
      await actions.apply(ChangeSet(upsertBlocks: [b.movedTo(t(13))]));
      await pumpEventQueue();
      expect(remote.calls.last, 'update me/e1 定例会議 13:0');

      // 完了にするだけなら Google には送らない
      final count = remote.calls.length;
      await actions.apply(await actions.setDone(await imported(), true));
      await pumpEventQueue();
      expect(remote.calls.length, count);

      // 削除 → Google からも削除、元に戻す → Google の予定も復活
      final inverse = await actions.apply(
        await actions.deleteBlock(await imported()),
      );
      await pumpEventQueue();
      expect(remote.calls.last, 'delete me/e1');
      await actions.apply(inverse);
      await pumpEventQueue();
      expect(remote.calls.last, startsWith('update me/e1'));
    });

    test('NeoCalendar で作った予定は Google に送らない', () async {
      final actions = container.read(calendarActionsProvider);
      await actions.apply(
        ChangeSet(
          upsertBlocks: [
            Block(id: 'mine', title: '自分の予定', start: t(15), end: t(16)),
          ],
        ),
      );
      await pumpEventQueue();
      expect(remote.calls, isEmpty);
    });

    test('有料プランでなければ同期も Google への反映もしない', () async {
      final controller = container.read(googleCalendarControllerProvider);
      expect(await controller.syncNow(), 1);
      final b = await imported();

      await setPlan(AiPlan.none);
      expect(container.read(googleCalendarEntitledProvider), isFalse);
      expect(controller.active, isFalse);
      await expectLater(
        controller.syncNow(),
        throwsA(isA<GoogleCalendarPlanRequired>()),
      );
      await expectLater(
        controller.connect(),
        throwsA(isA<GoogleCalendarPlanRequired>()),
      );

      // 取り込んだ予定は残り、NeoCalendar で動かしても Google には送らない
      await container
          .read(calendarActionsProvider)
          .apply(ChangeSet(upsertBlocks: [b.movedTo(t(13))]));
      await pumpEventQueue();
      expect(remote.calls.where((c) => c.startsWith('update')), isEmpty);
      expect((await imported()).start, t(13));

      // どのプランでも使える（AI のないミニでも）
      for (final plan in AiPlan.paid) {
        await setPlan(plan);
        expect(controller.active, isTrue, reason: plan.name);
      }
    });
  });
}
