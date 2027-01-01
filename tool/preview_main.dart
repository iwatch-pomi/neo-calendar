// アドオン一覧のプレビュー画像を撮るための起動ファイル（アプリには含まれない）。
//
// デモモードに加えて、Googleカレンダーに接続済み・ライトプラン加入済みの状態で起動する。
// Googleカレンダーは偽物（下の _SampleRemote）で、ネットワークには出ない。
//
//   flutter build web -t tool/preview_main.dart --no-web-resources-cdn \
//     --dart-define=DEMO_NOW=2026-12-01T10:40:00
//
// `?link=neocalendar://pack/<パックID>` を付けて開くと、ストアのリンクから開いたときの画面を撮れる。
// `?theme=sakura` で着せかえを選んだ状態にできる（ストアの着せかえをいくつか追加済み）。
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:neo_calendar/app.dart';
import 'package:neo_calendar/core/settings.dart';
import 'package:neo_calendar/data/demo_seed.dart';
import 'package:neo_calendar/data/memory_repository.dart';
import 'package:neo_calendar/data/providers.dart';
import 'package:neo_calendar/features/addons/ai/ai_models.dart';
import 'package:neo_calendar/features/addons/ai/ai_providers.dart';
import 'package:neo_calendar/features/addons/ai/billing_service.dart';
import 'package:neo_calendar/data/models.dart';
import 'package:neo_calendar/features/addons/culture/culture_logic.dart';
import 'package:neo_calendar/features/addons/google_calendar/google_all_day.dart';
import 'package:neo_calendar/features/addons/google_calendar/google_calendar_controller.dart';
import 'package:neo_calendar/features/addons/google_calendar/google_calendar_remote.dart';
import 'package:neo_calendar/features/addons/google_calendar/google_calendar_sync.dart';
import 'package:neo_calendar/features/addons/routine/routine_logic.dart';
import 'package:neo_calendar/features/addons/store/store_links.dart';
import 'package:neo_calendar/features/addons/store/store_pack_service.dart';
import 'package:neo_calendar/features/addons/theme/app_theme.dart';
import 'package:neo_calendar/features/notifications/notification_service.dart';
import 'package:neo_calendar/features/notifications/web_push/push_browser.dart';
import 'package:neo_calendar/features/notifications/web_push/web_push_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

const _demoNow = String.fromEnvironment(
  'DEMO_NOW',
  defaultValue: '2026-12-01T10:40:00',
);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('ja');

  final fixedNow = DateTime.parse(_demoNow);
  final launched = DateTime.now();
  DateTime clock() => fixedNow.add(DateTime.now().difference(launched));

  final memory = MemoryRepository();
  await seedDemoData(memory, now: clock(), newId: const Uuid().v4);
  await memory.setAddonEnabled(googleCalendarAddonId, true);
  await memory.setAddonEnabled(aiAddonId, true);
  await memory.setAddonConfig(googleCalendarAddonId, {
    'account': 'sample@gmail.com',
    'calendars': ['main', 'job'],
    'mode': Uri.base.queryParameters['gmode'] ?? 'edit',
    'addFilter': 'fixed',
    // Web では起動時の同期に Google の確認が要るので、終日の予定は先に入れておく
    allDayConfigKey: encodeAllDayEvents(
      await _SampleRemote(fixedNow).listEvents('main', fixedNow, fixedNow),
    ),
  });
  // `?consent=no` で、AIへの同意がまだの状態にする
  await memory.setAddonConfig(aiAddonId, {
    'consent': Uri.base.queryParameters['consent'] != 'no',
  });
  // ?routine=1 で、ルーティン（時間割）の見本を入れる
  if (Uri.base.queryParameters['routine'] == '1') {
    await memory.setAddonEnabled(routineAddonId, true);
    await memory.setAddonConfig(routineAddonId, {
      'routines': [
        for (final (i, (title, days, start, end, tint, strength, kind))
            in const [
              ('線形代数', [1, 3], 9 * 60, 10 * 60 + 30, 'blue', 'normal', 'fixed'),
              ('英語', [2, 4], 9 * 60, 10 * 60 + 30, 'green', 'normal', 'fixed'),
              (
                '有機化学',
                [2, 5],
                10 * 60 + 40,
                12 * 60 + 10,
                'orange',
                'normal',
                'fixed',
              ),
              (
                '第二外国語',
                [1],
                13 * 60,
                14 * 60 + 30,
                'yellow',
                'normal',
                'fixed',
              ),
              ('化学実験', [4], 13 * 60, 16 * 60 + 10, 'purple', 'light', 'fixed'),
              (
                'ゼミ',
                [3],
                16 * 60 + 20,
                17 * 60 + 50,
                'pink',
                'strong',
                'fixed',
              ),
              ('ジム', [1, 5], 19 * 60, 20 * 60, 'gray', 'light', 'flex'),
            ].indexed)
          {
            'id': 'sample$i',
            'title': title,
            'weekdays': days,
            'startMin': start,
            'endMin': end,
            'kind': kind,
            'tint': tint,
            'strength': strength,
            'startDate': '2026-10-01',
            'endDate': '2027-01-31',
          },
      ],
    });
  }
  // ?culture=wide で、横に広がった継代の系統図の見本を入れる
  if (Uri.base.queryParameters['culture'] == 'wide') {
    const id = Uuid();
    var line = newCultureLine(
      id: id.v4(),
      nodeId: id.v4(),
      name: '培養',
      firstNodeName: '培養1',
      vessel: CultureVessel.tube,
      startedAt: fixedNow,
      intervalDays: 2,
    );
    CultureLine split(CultureLine l, String parent, List<String> names) =>
        passage(
          l,
          l.nodes.firstWhere((n) => n.name == parent).id,
          children: [for (final n in names) (n, CultureVessel.tube)],
          at: fixedNow,
          newId: id.v4,
        );
    line = split(line, '培養1', ['継代1', '継代2', '継代3']);
    line = split(line, '継代1', ['継代4']);
    line = split(line, '継代4', ['継代5']);
    line = split(line, '継代5', ['継代6', '継代7', '継代8']);
    await memory.saveCulture(line);
  }
  // ?addons=culture,plan_pack で、そのアドオンをオンにする
  for (final id in (Uri.base.queryParameters['addons'] ?? '').split(',')) {
    if (id.isNotEmpty) await memory.setAddonEnabled(id, true);
  }
  await memory.setAddonEnabled(themeAddonId, true);
  var themes = const ThemeSettings();
  for (final id in ['sakura', 'ocean', 'lavender', 'sunset', 'forest']) {
    final json = await rootBundle.loadString('store/public/themes/$id.json');
    themes = ThemeSettings.fromConfig(
      themes.install(parseStoreTheme(jsonDecode(json), id: id)),
    );
  }
  await memory.setAddonConfig(
    themeAddonId,
    themes.select(Uri.base.queryParameters['theme'] ?? defaultThemeId),
  );

  final query = Uri.base.queryParameters;
  final container = ProviderContainer(
    overrides: [
      // ?push=ok で、Web 版の通知を本物のブラウザの機能で動かす（サーバーはまね）。?push=preparing は準備中
      if (query['push'] case final push?)
        notificationServiceProvider.overrideWith(
          (ref) => WebPushService(
            browser: createPushBrowser(),
            uid: 'demo',
            prefs: ref.watch(sharedPreferencesProvider),
            openedDay: query['day'],
            call: (data) async {
              debugPrint('webPush ${jsonEncode(data)}');
              if (push != 'ok') throw const PushException(preparingMessage);
              return {'publicKey': query['key'] ?? ''};
            },
          ),
        ),
      // ?here=iphone で、有料プランの画面を iPhone で買う場合の表示にする
      if (query['here'] == 'iphone')
        billingServiceProvider.overrideWithValue(
          DemoBillingService(onPurchased: (_) {}, store: PlanStore.appStore),
        ),
      demoModeProvider.overrideWithValue(true),
      clockProvider.overrideWithValue(clock),
      memoryRepositoryProvider.overrideWithValue(memory),
      sharedPreferencesProvider.overrideWithValue(
        await SharedPreferences.getInstance(),
      ),
      googleCalendarSupportedProvider.overrideWithValue(true),
      googleCalendarRemoteProvider.overrideWithValue(_SampleRemote(fixedNow)),
      addonStoreUrlProvider.overrideWithValue('https://store.example'),
      storeLinkStreamProvider.overrideWithValue(_linkFromQuery()),
    ],
  );
  // ?plan=none で未加入（有料プランの画面の撮影用）
  container.read(demoAiServiceProvider).plan = AiPlan.values.byName(
    Uri.base.queryParameters['plan'] ?? AiPlan.plus.name,
  );

  // ?contract=web,appStore で契約中にする（web:issue は支払いの失敗、web:end は解約済み）
  container.read(demoAiServiceProvider).webPurchase = true;
  container.read(demoAiServiceProvider).subscriptions = [
    for (final c in (query['contract'] ?? '').split(','))
      if (c.isNotEmpty)
        PlanSubscription(
          store: PlanStore.values.byName(c.split(':').first),
          plan: container.read(demoAiServiceProvider).plan,
          expiresAt: DateTime(fixedNow.year + 1, 1, 1),
          willRenew: !c.endsWith(':end'),
          billingIssue: c.endsWith(':issue'),
        ),
  ];

  runApp(
    UncontrolledProviderScope(
      container: container,
      child: const NeoCalendarApp(),
    ),
  );
}

/// `?link=` で渡されたストアのリンク（ホームが出てから届ける）。
Stream<Uri> _linkFromQuery() {
  final link = Uri.base.queryParameters['link'];
  if (link == null) return const Stream.empty();
  return Stream.fromFuture(
    Future.delayed(const Duration(seconds: 1), () => Uri.parse(link)),
  ).asBroadcastStream();
}

/// 見本の Googleカレンダー。
class _SampleRemote implements GoogleCalendarRemote {
  _SampleRemote(this.now);
  final DateTime now;

  DateTime _at(int h, [int m = 0]) =>
      DateTime(now.year, now.month, now.day, h, m);

  @override
  Future<List<GCalendar>> listCalendars() async => const [
    GCalendar(id: 'main', name: 'sample@gmail.com', primary: true),
    GCalendar(id: 'job', name: 'アルバイト'),
    GCalendar(id: 'holiday', name: '日本の祝日', writable: false),
  ];

  @override
  Future<List<GEvent>> listEvents(
    String calendarId,
    DateTime from,
    DateTime to,
  ) async => switch (calendarId) {
    'main' => [
      GEvent(
        id: 'g1',
        calendarId: 'main',
        title: '歯医者',
        start: _at(18, 30),
        end: _at(19, 10),
      ),
      // 終日の予定（1ヶ月の表示で、日をまたぐ帯になる）
      GEvent(
        id: 'g3',
        calendarId: 'main',
        title: '学会（京都）',
        start: DateTime(now.year, now.month, now.day + 3),
        end: DateTime(now.year, now.month, now.day + 6),
        allDay: true,
      ),
      GEvent(
        id: 'g4',
        calendarId: 'main',
        title: '冬季休業',
        start: DateTime(now.year, now.month, now.day + 24),
        end: DateTime(now.year, now.month, now.day + 33),
        allDay: true,
      ),
    ],
    'job' => [
      GEvent(
        id: 'g2',
        calendarId: 'job',
        title: '塾講師のアルバイト',
        start: _at(19, 30),
        end: _at(21, 30),
      ),
    ],
    _ => const [],
  };

  @override
  Future<void> updateEvent(
    String calendarId,
    String eventId, {
    required String title,
    required DateTime start,
    required DateTime end,
    required String description,
  }) async {}

  @override
  Future<void> deleteEvent(String calendarId, String eventId) async {}

  @override
  Future<String> insertEvent(
    String calendarId, {
    required String title,
    required DateTime start,
    required DateTime end,
    required String description,
    required String neoBlockId,
  }) async => 'sample-$neoBlockId';
}
