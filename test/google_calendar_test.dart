import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:neo_calendar/core/theme.dart';
import 'package:neo_calendar/features/addons/google_calendar/google_calendar_addon.dart';
import 'package:neo_calendar/core/event_tint.dart';
import 'package:neo_calendar/data/change_set.dart';
import 'package:neo_calendar/data/memory_repository.dart';
import 'package:neo_calendar/data/models.dart';
import 'package:neo_calendar/data/providers.dart';
import 'package:neo_calendar/features/addons/ai/ai_models.dart';
import 'package:neo_calendar/features/addons/ai/ai_providers.dart';
import 'package:neo_calendar/features/addons/google_calendar/google_all_day.dart';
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

  /// 今つないでいるアカウントのカレンダー。
  List<GCalendar> calendars = const [
    GCalendar(id: 'me', name: 'メイン', primary: true),
  ];

  /// true なら、[calendars] に無いカレンダーは Google と同じく Not Found になる。
  bool strict = false;

  @override
  Future<List<GCalendar>> listCalendars() async => calendars;

  @override
  Future<List<GEvent>> listEvents(
    String calendarId,
    DateTime from,
    DateTime to,
  ) async {
    if (strict && !calendars.any((c) => c.id == calendarId)) {
      throw const GoogleCalendarException(404, 'Not Found');
    }
    return events[calendarId] ?? const [];
  }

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
    final list = events[calendarId];
    final i = list?.indexWhere((e) => e.id == eventId) ?? -1;
    if (i >= 0) {
      list![i] = GEvent(
        id: eventId,
        calendarId: calendarId,
        title: title,
        start: start,
        end: end,
        description: description,
        neoBlockId: list[i].neoBlockId,
      );
    }
  }

  @override
  Future<void> deleteEvent(String calendarId, String eventId) async {
    calls.add('delete $calendarId/$eventId');
    events[calendarId]?.removeWhere((e) => e.id == eventId);
  }

  int _next = 0;

  @override
  Future<String> insertEvent(
    String calendarId, {
    required String title,
    required DateTime start,
    required DateTime end,
    required String description,
    required String neoBlockId,
  }) async {
    final id = 'new${_next++}';
    calls.add('insert $calendarId $title ${start.hour}:${start.minute}');
    (events[calendarId] ??= []).add(
      GEvent(
        id: id,
        calendarId: calendarId,
        title: title,
        start: start,
        end: end,
        neoBlockId: neoBlockId,
      ),
    );
    return id;
  }
}

/// テスト用の Googleアカウント接続（画面を出さない）。
class FakeAuthorizer extends GoogleCalendarAuthorizer {
  final List<String> calls = [];

  @override
  Future<String> connect(GoogleSyncMode mode) async {
    calls.add('connect ${mode.name}');
    return 'me@example.com';
  }

  @override
  Future<String?> token(GoogleSyncMode mode) async => 'token';

  @override
  Future<void> disconnect() async => calls.add('disconnect');
}

/// Web 版の Googleアカウント接続：トークンはボタンを押したときにしか取り直せない。
class WebFakeAuthorizer extends GoogleCalendarAuthorizer {
  final List<String> calls = [];
  bool hasToken = false;

  /// Google の小さな画面を出せるか（ブラウザに止められたら false）。
  bool popupAllowed = true;

  @override
  bool get needsUserGesture => true;

  @override
  Future<String?> connect(GoogleSyncMode mode) async {
    calls.add('connect ${mode.name}');
    if (!popupAllowed) throw Exception('popup blocked');
    hasToken = true;
    return null;
  }

  @override
  Future<String?> token(GoogleSyncMode mode) async => hasToken ? 'token' : null;

  @override
  Future<void> disconnect() async => calls.add('disconnect');
}

void main() {
  // 「見るだけ」のお知らせ（SnackBar）を出すため
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Google の予定の読み取り', () {
    test('時間指定の予定と終日の予定を読み分け、削除済みの予定は除く', () {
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

      expect(timed.allDay, isFalse);

      // 終日の予定：終わりの日付は含まない（12/1〜12/2 の2日間）
      final allDay = HttpGoogleCalendarRemote.parseEvent('me', {
        'id': 'b',
        'summary': '学会',
        'start': {'date': '2026-12-01'},
        'end': {'date': '2026-12-03'},
      });
      expect(allDay!.allDay, isTrue);
      expect(allDay.start, DateTime(2026, 12, 1));
      expect(allDay.end, DateTime(2026, 12, 3));
      final a = AllDayEvent.fromGEvent(allDay);
      expect(a.isOn(DateTime(2026, 12, 2, 15)), isTrue);
      expect(a.isOn(DateTime(2026, 12, 3)), isFalse);
      final back = AllDayEvent.fromMap(a.toMap())!;
      expect(back.start, a.start);
      expect(back.end, a.end);
      expect(back.title, '学会');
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

  group('使い方の設定', () {
    test('見るだけ・編集する、追加する予定、追加先を読み取る', () {
      const none = GoogleCalendarConfig();
      expect(none.mode, isNull);
      expect(none.canEdit, isFalse);
      expect(none.addFilter, GoogleAddFilter.none);

      final edit = GoogleCalendarConfig.fromMap({
        'mode': 'edit',
        'addFilter': 'all',
        'writeCalendar': 'lab',
      });
      expect(edit.canEdit, isTrue);
      expect(edit.effectiveAddFilter, GoogleAddFilter.all);
      expect(edit.writeCalendar, 'lab');

      final view = GoogleCalendarConfig.fromMap({
        'mode': 'view',
        'addFilter': 'all',
      });
      expect(view.canEdit, isFalse);
      expect(view.effectiveAddFilter, GoogleAddFilter.none);
      expect(
        GoogleCalendarConfig.fromMap({'mode': 'x', 'addFilter': 'y'}).mode,
        isNull,
      );
      expect(
        googleScopesFor(GoogleSyncMode.view),
        everyElement(endsWith('.readonly')),
      );
      expect(
        googleScopesFor(GoogleSyncMode.edit),
        contains(endsWith('/calendar.events')),
      );
    });

    test('追加する予定の種類', () {
      final fixed = Block(
        id: 'a',
        title: 'a',
        start: t(9),
        end: t(10),
        kind: BlockKind.fixed,
      );
      final flex = Block(
        id: 'b',
        title: 'b',
        start: t(9),
        end: t(10),
        kind: BlockKind.flex,
      );
      final google = Block(
        id: 'c',
        title: 'c',
        start: t(9),
        end: t(10),
        addonId: googleCalendarAddonId,
        externalId: 'x',
        externalCalendarId: 'me',
      );
      expect(GoogleAddFilter.none.accepts(fixed), isFalse);
      expect(GoogleAddFilter.fixed.accepts(fixed), isTrue);
      expect(GoogleAddFilter.fixed.accepts(flex), isFalse);
      expect(GoogleAddFilter.all.accepts(flex), isTrue);
      expect(GoogleAddFilter.all.accepts(google), isFalse);
      expect(GoogleAddFilter.all.widerThan(GoogleAddFilter.fixed), isTrue);
      expect(GoogleAddFilter.none.widerThan(GoogleAddFilter.fixed), isFalse);
    });
  });

  group('ラボカレでの変更を Google に反映', () {
    late MemoryRepository repo;
    late FakeRemote remote;
    late FakeAuthorizer authorizer;
    late ProviderContainer container;

    /// デモの AI サービスのプランを変える（Googleカレンダー連携はミニ以上）。
    Future<void> setPlan(AiPlan plan) async {
      container.read(demoAiServiceProvider).plan = plan;
      container.read(aiStatusNotifierProvider).recheck();
      await container.read(aiStatusNotifierProvider).load();
    }

    setUp(() async {
      repo = MemoryRepository();
      remote = FakeRemote()
        ..events['me'] = [ev('e1', t(10), t(11), title: '定例会議')];
      await repo.setAddonEnabled(googleCalendarAddonId, true);
      await repo.setAddonConfig(googleCalendarAddonId, {
        'account': 'me@example.com',
        'calendars': ['me'],
        'mode': 'edit',
      });
      authorizer = FakeAuthorizer();
      container = ProviderContainer(
        overrides: [
          demoModeProvider.overrideWithValue(true),
          memoryRepositoryProvider.overrideWithValue(repo),
          clockProvider.overrideWithValue(() => t(9)),
          googleCalendarSupportedProvider.overrideWithValue(true),
          googleCalendarRemoteProvider.overrideWithValue(remote),
          googleCalendarAuthorizerProvider.overrideWithValue(authorizer),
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

    Future<List<Block>> all() => repo.getBlocks(t(0), t(0, 0, 2));

    Future<Block> imported() async =>
        (await all()).where(isImportedFromGoogle).single;

    Future<Block> byId(String id) async =>
        (await all()).singleWhere((b) => b.id == id);

    /// 設定を変えて、反映を待つ。
    Future<void> configure(Map<String, Object?> config) async {
      await repo.setAddonConfig(googleCalendarAddonId, config);
      await pumpEventQueue();
    }

    Block mine(
      String id,
      String title,
      DateTime start, {
      BlockKind kind = BlockKind.fixed,
    }) => Block(
      id: id,
      title: title,
      start: start,
      end: start.add(const Duration(hours: 1)),
      kind: kind,
    );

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

    test('見るだけ：Google の予定の変更・削除は元に戻し、Google には何も送らない', () async {
      await configure({'mode': 'view', 'addFilter': 'all'});
      final controller = container.read(googleCalendarControllerProvider);
      expect(controller.config.canEdit, isFalse);
      expect(controller.config.effectiveAddFilter, GoogleAddFilter.none);
      await controller.syncNow();
      final actions = container.read(calendarActionsProvider);

      await actions.apply(
        ChangeSet(upsertBlocks: [(await imported()).movedTo(t(13))]),
      );
      await pumpEventQueue();
      expect((await imported()).start, t(10));
      await actions.apply(await actions.deleteBlock(await imported()));
      await pumpEventQueue();
      expect((await imported()).title, '定例会議');

      // 自分の予定は自由に変えられ、Google には追加しない
      await actions.apply(ChangeSet(upsertBlocks: [mine('m', '自分の予定', t(15))]));
      await actions.apply(
        ChangeSet(upsertBlocks: [(await byId('m')).movedTo(t(16))]),
      );
      await pumpEventQueue();
      expect((await byId('m')).start, t(16));
      expect(remote.calls, isEmpty);
    });

    test('使い方をまだ選んでいなければ、見るだけと同じ', () async {
      await configure({'mode': null});
      final controller = container.read(googleCalendarControllerProvider);
      expect(controller.config.mode, isNull);
      await controller.syncNow();
      await container
          .read(calendarActionsProvider)
          .apply(ChangeSet(upsertBlocks: [(await imported()).movedTo(t(13))]));
      await pumpEventQueue();
      expect((await imported()).start, t(10));
      expect(remote.calls, isEmpty);
    });

    test('ずらせない予定だけ：作った固定の予定を Google に追加して、つなぐ', () async {
      await configure({'addFilter': 'fixed'});
      final controller = container.read(googleCalendarControllerProvider);
      await controller.syncNow();
      final actions = container.read(calendarActionsProvider);
      await actions.apply(
        ChangeSet(
          upsertBlocks: [
            mine('m', '打ち合わせ', t(15)),
            mine('f', '資料作り', t(17), kind: BlockKind.flex),
          ],
        ),
      );
      await pumpEventQueue();
      expect(remote.calls, ['insert me 打ち合わせ 15:0']);
      final added = await byId('m');
      expect(added.externalId, 'new0');
      expect(added.externalCalendarId, 'me');
      expect(added.addonId, isNull);
      expect(isImportedFromGoogle(added), isFalse);
      expect((await byId('f')).isExternal, isFalse);

      // 同期しても重複して取り込まない
      expect(await controller.syncNow(), 0);
      expect((await all()).length, 3);

      // 動かす → Google も動く（種類などはラボカレのまま）
      await actions.apply(
        ChangeSet(upsertBlocks: [(await byId('m')).movedTo(t(18))]),
      );
      await pumpEventQueue();
      expect(remote.calls.last, 'update me/new0 打ち合わせ 18:0');

      // Google で消した → 同期でラボカレからも消える
      remote.events['me']!.removeWhere((e) => e.id == 'new0');
      await controller.syncNow();
      expect((await all()).map((b) => b.id), isNot(contains('m')));
      expect((await all()).map((b) => b.id), contains('f'));
    });

    test('ずらせる予定も：設定を広げたら、今ある予定をまとめて追加できる', () async {
      final controller = container.read(googleCalendarControllerProvider);
      await controller.syncNow();
      final actions = container.read(calendarActionsProvider);
      await actions.apply(
        ChangeSet(
          upsertBlocks: [mine('f', '資料作り', t(15), kind: BlockKind.flex)],
        ),
      );
      await pumpEventQueue();
      expect(remote.calls, isEmpty);

      remote.calendars = const [
        GCalendar(id: 'me', name: 'メイン', primary: true),
        GCalendar(id: 'lab', name: '研究室'),
      ];
      await controller.setAddFilter(GoogleAddFilter.all);
      await controller.setWriteCalendar('lab');
      await pumpEventQueue();
      final pending = await controller.pendingAdditions(GoogleAddFilter.all);
      expect(pending.map((b) => b.id), ['f']);
      await controller.addExisting(pending);
      expect(remote.calls, ['insert lab 資料作り 15:0']);
      expect((await byId('f')).externalCalendarId, 'lab');

      // 追加先は取り込むカレンダーでなくても、同期で変更を受け取る
      remote.events['lab'] = [
        GEvent(
          id: 'new0',
          calendarId: 'lab',
          title: '資料作り（改）',
          start: t(16),
          end: t(17),
          neoBlockId: 'f',
        ),
      ];
      await controller.syncNow();
      final f = await byId('f');
      expect(f.title, '資料作り（改）');
      expect(f.isFlex, isTrue);
      expect(await controller.pendingAdditions(GoogleAddFilter.all), isEmpty);
    });

    test('見るだけにすると、追加した予定とのつながりを外し、重複して取り込まない', () async {
      await configure({'addFilter': 'fixed'});
      final controller = container.read(googleCalendarControllerProvider);
      await controller.syncNow();
      final actions = container.read(calendarActionsProvider);
      await actions.apply(ChangeSet(upsertBlocks: [mine('m', '打ち合わせ', t(15))]));
      await pumpEventQueue();
      expect((await byId('m')).isExternal, isTrue);

      await controller.setMode(GoogleSyncMode.view);
      await pumpEventQueue();
      expect((await byId('m')).isExternal, isFalse);
      await controller.syncNow();
      expect((await all()).length, 2);
      await actions.apply(
        ChangeSet(upsertBlocks: [(await byId('m')).movedTo(t(18))]),
      );
      await pumpEventQueue();
      expect((await byId('m')).start, t(18));
      expect(remote.calls, ['insert me 打ち合わせ 15:0']);

      // 編集するに戻すと、書き込みの権限を求め、同期でつなぎ直す
      await controller.setMode(GoogleSyncMode.edit);
      await pumpEventQueue();
      expect(authorizer.calls, ['connect edit']);
      await controller.syncNow();
      expect((await byId('m')).externalId, 'new0');
      expect((await all()).length, 2);
    });

    test('終日の予定は予定にせず、日付の上に出すために残す', () async {
      remote.events['me']!.add(
        GEvent(
          id: 'd1',
          calendarId: 'me',
          title: '学会',
          start: DateTime(2026, 12, 1),
          end: DateTime(2026, 12, 3),
          allDay: true,
        ),
      );
      // 取り込まない設定のカレンダーの終日の予定は出さない
      remote.events['other'] = [
        GEvent(
          id: 'd2',
          calendarId: 'other',
          title: '祝日',
          start: DateTime(2026, 12, 1),
          end: DateTime(2026, 12, 2),
          allDay: true,
        ),
      ];
      final controller = container.read(googleCalendarControllerProvider);
      expect(await controller.syncNow(), 1);
      expect((await all()).map((b) => b.title), ['定例会議']);
      await pumpEventQueue();

      expect(container.read(googleAllDayOnProvider(t(0))).map((e) => e.title), [
        '学会',
      ]);
      expect(container.read(googleAllDayOnProvider(t(0, 0, 2))), hasLength(1));
      expect(container.read(googleAllDayOnProvider(t(0, 0, 3))), isEmpty);

      // 接続を解除すると消える
      await controller.disconnect();
      await pumpEventQueue();
      expect(container.read(googleAllDayEventsProvider), isEmpty);
    });

    test('取り込む予定の色：新しい予定はその色で取り込み、色を変えていない予定は塗り替える', () async {
      remote.events['me']!.add(ev('e2', t(14), t(15), title: '面談'));
      final controller = container.read(googleCalendarControllerProvider);
      // ブルーにしてから取り込む → 2件ともブルー
      await controller.setImportTint(EventTint.blue);
      await pumpEventQueue();
      expect(container.read(googleImportTintProvider), EventTint.blue);
      expect(await controller.syncNow(), 2);
      const blue = BlockTint(EventTint.blue, TintStrength.normal);
      for (final b in (await all()).where(isImportedFromGoogle)) {
        expect(BlockTint.decode(b.colorValue), blue);
      }

      // 1件だけ自分でピンクに変える（色だけなので Google には送らない）
      final calls = remote.calls.length;
      final mtg = await byId(googleBlockId('me', 'e1'));
      await container
          .read(calendarActionsProvider)
          .apply(
            ChangeSet(
              upsertBlocks: [
                mtg.copyWith(
                  colorValue: const BlockTint(
                    EventTint.pink,
                    TintStrength.normal,
                  ).value,
                ),
              ],
            ),
          );
      await pumpEventQueue();
      expect(remote.calls.length, calls);

      // 設定をオレンジにする → 色を変えていない「面談」だけオレンジ
      await controller.setImportTint(EventTint.orange);
      await pumpEventQueue();
      expect(
        BlockTint.decode((await byId(googleBlockId('me', 'e2'))).colorValue)
            ?.tint,
        EventTint.orange,
      );
      expect(
        BlockTint.decode((await byId(googleBlockId('me', 'e1'))).colorValue)
            ?.tint,
        EventTint.pink,
      );

      // いつもの色に戻すと、色の指定が消える。次の同期でも色は残る
      await controller.setImportTint(EventTint.standard);
      await pumpEventQueue();
      expect((await byId(googleBlockId('me', 'e2'))).colorValue, isNull);
      remote.events['me']![0] = ev('e1', t(10), t(12), title: '定例会議');
      await controller.syncNow();
      expect(
        BlockTint.decode((await byId(googleBlockId('me', 'e1'))).colorValue)
            ?.tint,
        EventTint.pink,
      );
    });

    test('カレンダーを選び直しても、選んだ色で取り込む', () async {
      remote.events['lab'] = [ev('L1', t(14), t(15), cal: 'lab', title: '輪講')];
      final controller = container.read(googleCalendarControllerProvider);
      await controller.setImportTint(EventTint.blue);
      await pumpEventQueue();
      await controller.setCalendarSelected('lab', true);
      final b = await byId(googleBlockId('lab', 'L1'));
      expect(BlockTint.decode(b.colorValue)?.tint, EventTint.blue);
    });

    test('同期の途中でカレンダーを選んでも、選んだカレンダーの予定が入る', () async {
      remote.events['lab'] = [ev('L1', t(14), t(15), cal: 'lab', title: '輪講')];
      final controller = container.read(googleCalendarControllerProvider);
      final running = controller.syncNow();
      await controller.setCalendarSelected('lab', true);
      await running;
      expect((await byId(googleBlockId('lab', 'L1'))).title, '輪講');
    });

    testWidgets('アドオンの画面で、取り込む予定の色を選べる', (tester) async {
      tester.view.physicalSize = const Size(1179, 2556);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: buildTheme(),
            home: const GoogleCalendarScreen(),
          ),
        ),
      );
      // カレンダーの一覧の読み込みを待つ（読み込むと、色の欄が下にずれる）
      await tester.runAsync(pumpEventQueue);
      await tester.pumpAndSettle();
      // 画面の上に、AI は Google の予定の名前を読まず時間枠だけを確かめると書いてある
      expect(find.byKey(const ValueKey('gcal-ai-note')), findsOneWidget);
      expect(find.textContaining('名前やメモは、AIに送りません'), findsOneWidget);
      final green = find.byKey(const ValueKey('block-tint-green'));
      await tester.dragUntilVisible(
        green,
        find.byType(ListView),
        const Offset(0, -150),
      );
      await tester.pumpAndSettle();
      expect(find.text('取り込む予定の色'), findsOneWidget);
      await tester.tap(green);
      await tester.pumpAndSettle();
      // 保存は本物の非同期の処理なので、待ってから画面を更新する
      await tester.runAsync(pumpEventQueue);
      await tester.pumpAndSettle();
      expect(
        container.read(googleCalendarConfigProvider).importTint,
        EventTint.green,
      );
      expect(find.text('グリーン'), findsOneWidget);
    });

    test('接続を解除すると、取り込んだ予定は消え、追加した予定は残る', () async {
      await configure({'addFilter': 'fixed'});
      final controller = container.read(googleCalendarControllerProvider);
      await controller.syncNow();
      await container
          .read(calendarActionsProvider)
          .apply(ChangeSet(upsertBlocks: [mine('m', '打ち合わせ', t(15))]));
      await pumpEventQueue();

      await controller.disconnect();
      await pumpEventQueue();
      final left = await all();
      expect(left.map((b) => b.id), ['m']);
      expect(left.single.isExternal, isFalse);
      expect(authorizer.calls, ['disconnect']);
      expect(controller.config.connected, isFalse);
    });

    test('別のアカウントにつなぎ直すと、前のアカウントのカレンダーは使わない', () async {
      await configure({'addFilter': 'fixed', 'writeCalendar': 'me'});
      final controller = container.read(googleCalendarControllerProvider);
      await controller.syncNow();
      await controller.disconnect();
      await pumpEventQueue();

      // 別のアカウント：前のカレンダー 'me' は Not Found になる
      remote
        ..strict = true
        ..calendars = const [GCalendar(id: 'you', name: 'メイン', primary: true)]
        ..events['you'] = [ev('y1', t(13), t(14), cal: 'you', title: 'ゼミ')];
      await controller.connect();
      await pumpEventQueue();

      expect(controller.config.calendars, ['you']);
      expect(controller.config.writeCalendar, isNull);
      expect((await all()).map((b) => b.title), ['ゼミ']);

      // ラボカレで作った予定は、新しいアカウントのカレンダーに追加する
      await container
          .read(calendarActionsProvider)
          .apply(ChangeSet(upsertBlocks: [mine('m', '打ち合わせ', t(15))]));
      await pumpEventQueue();
      expect(remote.calls.last, 'insert you 打ち合わせ 15:0');
    });

    test('前のアカウントのカレンダーが残っていても、同期は止まらず設定から外す', () async {
      final controller = container.read(googleCalendarControllerProvider);
      await controller.syncNow();
      await container
          .read(calendarActionsProvider)
          .apply(ChangeSet(upsertBlocks: [mine('m', '打ち合わせ', t(15))]));
      // ラボカレから 'me' に追加した予定（つながりあり）
      await repo.apply(
        ChangeSet(upsertBlocks: [(await byId('m')).withExternal('me', 'x1')]),
      );
      await configure({
        'account': 'you@example.com',
        'calendars': ['me', 'you'],
        'writeCalendar': 'me',
      });
      remote
        ..strict = true
        ..calendars = const [GCalendar(id: 'you', name: 'メイン', primary: true)]
        ..events['you'] = [ev('y1', t(13), t(14), cal: 'you', title: 'ゼミ')];

      await controller.syncNow();
      await pumpEventQueue();

      expect(controller.config.calendars, ['you']);
      expect(controller.config.writeCalendar, isNull);
      final left = await all();
      expect(left.map((b) => b.title).toSet(), {'ゼミ', '打ち合わせ'});
      expect((await byId('m')).isExternal, isFalse);
    });

    test('ラボカレで作った予定は、追加しない設定なら Google に送らない', () async {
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

      // 取り込んだ予定は残り、ラボカレで動かしても Google には送らない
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

  group('Web 版の Googleカレンダー連携', () {
    late MemoryRepository repo;
    late FakeRemote remote;
    late WebFakeAuthorizer authorizer;
    late ProviderContainer container;

    setUp(() async {
      repo = MemoryRepository();
      remote = FakeRemote()
        ..events['me'] = [ev('e1', t(10), t(11), title: '定例会議')];
      await repo.setAddonEnabled(googleCalendarAddonId, true);
      await repo.setAddonConfig(googleCalendarAddonId, {
        'account': 'me@example.com',
        'calendars': ['me'],
        'mode': 'edit',
      });
      authorizer = WebFakeAuthorizer();
      container = ProviderContainer(
        overrides: [
          demoModeProvider.overrideWithValue(true),
          memoryRepositoryProvider.overrideWithValue(repo),
          clockProvider.overrideWithValue(() => t(9)),
          googleCalendarSupportedProvider.overrideWithValue(true),
          googleCalendarRemoteProvider.overrideWithValue(remote),
          googleCalendarAuthorizerProvider.overrideWithValue(authorizer),
        ],
      );
      container.listen(addonConfigProvider, (_, _) {});
      container.listen(addonEnabledProvider, (_, _) {});
      container.listen(aiStatusProvider, (_, _) {});
      await container.read(addonConfigProvider.future);
      await container.read(addonEnabledProvider.future);
      container.read(demoAiServiceProvider).plan = AiPlan.mini;
      container.read(aiStatusNotifierProvider).recheck();
      await container.read(aiStatusNotifierProvider).load();
    });

    tearDown(() => container.dispose());

    Future<Block> imported() async => (await repo.getBlocks(
      t(0),
      t(0, 0, 2),
    )).where(isImportedFromGoogle).single;

    test('確認が切れていたら自動同期せず、「Googleと同期する」で取り直して同期する', () async {
      final controller = container.read(googleCalendarControllerProvider);
      await controller.autoSync();
      expect(container.read(googleWebAuthNeededProvider), isTrue);
      expect(remote.calls, isEmpty);
      expect(authorizer.calls, isEmpty, reason: 'ボタンを押すまで Google の画面は出さない');

      expect(await controller.reauthorizeAndSync(), 1);
      expect(authorizer.calls, ['connect edit']);
      expect(container.read(googleWebAuthNeededProvider), isFalse);
      expect((await imported()).title, '定例会議');
    });

    test('接続すると、メインのカレンダーの ID をアカウントとして残す', () async {
      await repo.setAddonConfig(googleCalendarAddonId, {
        'account': null,
        'calendars': <String>[],
        'mode': 'view',
      });
      await pumpEventQueue();
      await container.read(googleCalendarControllerProvider).connect();
      await pumpEventQueue();
      final config = container.read(googleCalendarConfigProvider);
      expect(config.account, 'me');
      expect(config.calendars, ['me']);
    });

    test('予定を変えたときに確認を取り直せなければ、変更を元に戻して知らせる', () async {
      authorizer.hasToken = true;
      final controller = container.read(googleCalendarControllerProvider);
      await controller.syncNow();
      final b = await imported();

      // 確認が切れ、ブラウザに Google の画面を止められた
      authorizer
        ..hasToken = false
        ..popupAllowed = false;
      await container
          .read(calendarActionsProvider)
          .apply(ChangeSet(upsertBlocks: [b.movedTo(t(13))]));
      await pumpEventQueue();
      expect(remote.calls.where((c) => c.startsWith('update')), isEmpty);
      expect((await imported()).start, t(10), reason: 'Google と食い違わないよう元に戻す');
      expect(container.read(googleWebAuthNeededProvider), isTrue);

      // その場で取り直せれば、そのまま Google に反映する
      authorizer.popupAllowed = true;
      await container
          .read(calendarActionsProvider)
          .apply(ChangeSet(upsertBlocks: [(await imported()).movedTo(t(14))]));
      await pumpEventQueue();
      expect(remote.calls.last, 'update me/e1 定例会議 14:0');
      expect(container.read(googleWebAuthNeededProvider), isFalse);
    });
  });
}
