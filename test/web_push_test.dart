import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:neo_calendar/app.dart';
import 'package:neo_calendar/core/settings.dart';
import 'package:neo_calendar/core/theme.dart';
import 'package:neo_calendar/data/memory_repository.dart';
import 'package:neo_calendar/data/providers.dart';
import 'package:neo_calendar/features/notifications/notification_service.dart';
import 'package:neo_calendar/features/notifications/notification_settings.dart';
import 'package:neo_calendar/features/notifications/notification_settings_screen.dart';
import 'package:neo_calendar/features/notifications/web_push/push_browser_base.dart';
import 'package:neo_calendar/features/notifications/web_push/web_push_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class FakeBrowser implements PushBrowser {
  @override
  bool supported = true;
  @override
  String permission = 'default';
  String answer = 'granted';
  bool subscribed = false;
  bool failSubscribe = false;
  void Function(String day)? open;

  @override
  String get timeZone => 'Asia/Tokyo';

  @override
  Future<String> requestPermission() async => permission = answer;

  @override
  Future<String> subscribe(String publicKey) async {
    if (failSubscribe) throw Exception('push service error');
    if (publicKey != 'PUBLIC') throw StateError('鍵が違う');
    subscribed = true;
    return jsonEncode({
      'endpoint': 'https://push/1',
      'keys': {'p256dh': 'p', 'auth': 'a'},
    });
  }

  @override
  Future<String> unsubscribe() async {
    final was = subscribed;
    subscribed = false;
    return was ? 'https://push/1' : '';
  }

  @override
  void onOpen(void Function(String day) callback) => open = callback;
}

void main() {
  late FakeBrowser browser;
  late List<Map<String, Object?>> calls;
  String? failWith;
  late DateTime now;
  late SharedPreferences prefs;

  List<Object?> actions() => [for (final c in calls) c['action']];

  WebPushService service({String uid = 'u1', String? openedDay}) =>
      WebPushService(
        browser: browser,
        uid: uid,
        prefs: prefs,
        openedDay: openedDay,
        clock: () => now,
        call: (data) async {
          calls.add(data);
          final m = failWith;
          if (m != null) throw PushException(m);
          return data['action'] == 'key' ? {'publicKey': 'PUBLIC'} : {};
        },
      );

  setUpAll(() => initializeDateFormatting('ja'));
  setUp(() async {
    browser = FakeBrowser();
    calls = [];
    failWith = null;
    now = DateTime(2026, 12, 1, 10, 40);
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
  });

  group('登録', () {
    const on = NotificationSettings(enabled: true);

    test('許可されていなければ、サーバーに何も送らない', () async {
      await service().register(on);
      expect(calls, isEmpty);
    });

    test('宛先・設定・タイムゾーンを送る。同じ内容なら1日に1回だけ', () async {
      browser.permission = 'granted';
      await service().register(on);
      expect(actions(), ['key', 'register']);
      expect(calls.last, {
        'action': 'register',
        'subscription': {
          'endpoint': 'https://push/1',
          'keys': {'p256dh': 'p', 'auth': 'a'},
        },
        'settings': on.toJson(),
        'timeZone': 'Asia/Tokyo',
      });
      calls.clear();
      // ページを開き直しても、すぐには送らない
      await service().register(on);
      expect(calls, isEmpty);
      now = now.add(const Duration(hours: 21));
      await service().register(on);
      expect(actions(), contains('register'));
    });

    test('設定や人が変わったら、すぐに送る。失敗したら次にやり直す', () async {
      browser.permission = 'granted';
      await service().register(on);
      calls.clear();
      final changed = on.withCategory(
        NotifyCategory.fixed,
        const CategoryNotify(enabled: true, offsets: [30]),
      );
      failWith = '通信できませんでした';
      await expectLater(
        service().register(changed),
        throwsA(isA<PushException>()),
      );
      failWith = null;
      calls.clear();
      await service().register(changed);
      expect(actions(), contains('register'));
      calls.clear();
      await service(uid: 'u2').register(changed);
      expect(actions(), contains('register'));
    });

    test('やめるときは、ブラウザの宛先を先にやめる。サーバーに届かなくてもエラーにしない', () async {
      browser.permission = 'granted';
      final s = service();
      await s.register(on);
      failWith = '通信できませんでした';
      await s.cancelAll();
      expect(browser.subscribed, isFalse);
      expect(calls.last, {
        'action': 'unregister',
        'endpoint': 'https://push/1',
      });
      failWith = null;
      calls.clear();
      await s.register(on);
      expect(actions(), contains('register'));
    });

    test('通知から開いた日は、聞き手が付いてから届く', () async {
      final s = service(openedDay: '2026-12-05');
      await Future<void>.delayed(Duration.zero);
      final days = <String>[];
      final sub = s.taps.listen(days.add);
      browser.open!('2026-12-06');
      await Future<void>.delayed(Duration.zero);
      expect(days, ['2026-12-05', '2026-12-06']);
      await sub.cancel();
    });
  });

  group('画面', () {
    Future<ProviderContainer> pump(WidgetTester tester, {Widget? home}) async {
      tester.view
        ..physicalSize = const Size(400, 1600)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final container = ProviderContainer(
        overrides: [
          demoModeProvider.overrideWithValue(true),
          clockProvider.overrideWithValue(() => now),
          memoryRepositoryProvider.overrideWithValue(MemoryRepository()),
          sharedPreferencesProvider.overrideWithValue(prefs),
          notificationServiceProvider.overrideWithValue(service()),
        ],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child:
              home ??
              MaterialApp(
                theme: buildTheme(NeoColors.light),
                home: const NotificationSettingsScreen(),
              ),
        ),
      );
      await tester.pumpAndSettle();
      return container;
    }

    final toggle = find.byKey(const ValueKey('notify-enabled'));
    bool isOn(ProviderContainer c) =>
        c.read(notificationSettingsProvider).enabled;

    testWidgets('オンにすると、許可を求めて登録する。テストの通知を送れる', (tester) async {
      final c = await pump(tester);
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(isOn(c), isTrue);
      expect(actions(), ['key', 'register']);
      expect((calls.last['settings']! as Map)['enabled'], isTrue);
      await tester.tap(find.byKey(const ValueKey('notify-test')));
      await tester.pumpAndSettle();
      expect(calls.last, {'action': 'test', 'endpoint': 'https://push/1'});
      expect(find.textContaining('テストの通知を送りました'), findsOneWidget);

      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(isOn(c), isFalse);
      expect(actions().last, 'unregister');
      expect(browser.subscribed, isFalse);
    });

    testWidgets('登録に失敗したら、オンにしないで理由を出す', (tester) async {
      browser.failSubscribe = true;
      final c = await pump(tester);
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(isOn(c), isFalse);
      expect(find.textContaining('登録に失敗しました'), findsOneWidget);
    });

    testWidgets('許可されなければ、許可のし方を出し、もう一度ためせる', (tester) async {
      browser.answer = 'denied';
      final c = await pump(tester);
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(find.text('通知が許可されていません'), findsOneWidget);
      expect(find.textContaining('アプリ情報'), findsOneWidget);
      expect(find.byKey(const ValueKey('notify-test')), findsNothing);
      expect(actions(), ['key']);
      browser.answer = 'granted';
      await tester.tap(find.text('もう一度ためす'));
      await tester.pumpAndSettle();
      expect(isOn(c), isTrue);
      expect(actions().last, 'register');
      expect(find.text('通知が許可されていません'), findsNothing);
    });

    testWidgets('準備中・使えないブラウザでは、オンにできず理由を出す', (tester) async {
      failWith = preparingMessage;
      final c = await pump(tester);
      expect(find.text(preparingMessage), findsOneWidget);
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(isOn(c), isFalse);
      expect(browser.permission, 'default');
    });

    testWidgets('使えないブラウザ', (tester) async {
      browser.supported = false;
      await pump(tester);
      expect(find.textContaining('このブラウザでは通知を使えません'), findsOneWidget);
      expect(calls, isEmpty);
    });

    testWidgets('ホーム：開いたときと設定を変えたときに登録し、通知を押すとその日を開き、サインアウトで止める', (
      tester,
    ) async {
      browser.permission = 'granted';
      await prefs.setString(
        'notifications',
        jsonEncode(const NotificationSettings(enabled: true).toJson()),
      );
      final c = await pump(tester, home: const NeoCalendarApp());
      await tester.pump(const Duration(seconds: 2));
      expect(actions(), ['key', 'register']);
      calls.clear();
      await c
          .read(notificationSettingsProvider.notifier)
          .setCategory(
            NotifyCategory.flex,
            const CategoryNotify(enabled: false, offsets: [0]),
          );
      await tester.pump(const Duration(seconds: 2));
      expect(actions(), ['register']);

      browser.open!('2026-12-05');
      await tester.pumpAndSettle();
      expect(c.read(selectedDayProvider), DateTime(2026, 12, 5));

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
      expect(browser.subscribed, isFalse);
      expect(actions().last, 'unregister');
    });
  });
}
