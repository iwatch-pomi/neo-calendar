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
import 'package:neo_calendar/features/addons/google_calendar/google_calendar_controller.dart';
import 'package:neo_calendar/features/addons/google_calendar/google_calendar_remote.dart';
import 'package:neo_calendar/features/addons/google_calendar/google_calendar_sync.dart';
import 'package:neo_calendar/features/addons/store/store_links.dart';
import 'package:neo_calendar/features/addons/store/store_pack_service.dart';
import 'package:neo_calendar/features/addons/theme/app_theme.dart';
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
  });
  await memory.setAddonConfig(aiAddonId, {'consent': true});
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

  final container = ProviderContainer(
    overrides: [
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
