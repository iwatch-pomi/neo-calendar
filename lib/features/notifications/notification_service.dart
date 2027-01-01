import 'dart:async';

import 'dart:ui' show Color;

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:timezone/timezone.dart' as tz;

import '../../core/settings.dart';
import '../../data/providers.dart';
import '../addons/store/store_links.dart';
import 'notification_planner.dart';
import 'notification_settings.dart';
import 'web_push/push_browser.dart';
import 'web_push/web_push_service.dart';

/// 通知の許可の状態。
enum NotificationPermission { granted, denied, unknown }

/// 端末の通知（予約・取り消し・許可）。テストやWebでは何もしない実装に差し替える。
abstract class NotificationService {
  /// 通知の許可を求める（すでに決まっていれば、その結果を返す）。
  Future<NotificationPermission> requestPermission();

  /// 今の許可の状態（聞かずに調べる）。
  Future<NotificationPermission> permission();

  /// 予約している通知を、[notifications] にまるごと置き換える。
  Future<void> replaceAll(List<PlannedNotification> notifications);

  /// 予約している通知をすべて取り消す。
  Future<void> cancelAll();

  /// 通知を押したときの値（予定の日）。アプリを通知から開いたときも流れる。
  Stream<String> get taps;

  /// 端末の設定アプリの、このアプリの通知の画面を開く。
  Future<void> openSystemSettings();
}

/// 端末に予約するのではなく、サーバーから送る通知（Web 版）。
abstract class RemoteNotificationService implements NotificationService {
  /// 通知を使えない理由（画面に出す文）。使えるなら null。
  Future<String?> unavailableReason();

  /// この端末に、この設定で送るようサーバーに登録する。同じ内容なら、1日に1回だけ送る。
  /// 通知が許可されていなければ何もしない。
  Future<void> register(NotificationSettings settings, {bool force = false});

  /// 確かめるための通知を、この端末に送る。
  Future<void> sendTest(NotificationSettings settings);
}

final notificationServiceProvider = Provider<NotificationService>((ref) {
  if (kIsWeb) {
    final uid = ref.watch(currentUserProvider.select((u) => u.value?.uid));
    if (ref.watch(demoModeProvider) || uid == null) {
      return NoopNotificationService();
    }
    final day = ref.read(pageUriProvider)?.queryParameters['day'];
    if (day != null) ref.read(removePageQueryProvider)();
    return WebPushService(
      browser: createPushBrowser(),
      call: callWebPush,
      uid: uid,
      prefs: ref.watch(sharedPreferencesProvider),
      openedDay: day,
    );
  }
  final service = LocalNotificationService();
  ref.onDispose(service.dispose);
  return service;
});

/// 何もしない（Web のデモ用）。
class NoopNotificationService implements NotificationService {
  @override
  Future<NotificationPermission> requestPermission() async =>
      NotificationPermission.unknown;
  @override
  Future<NotificationPermission> permission() async =>
      NotificationPermission.unknown;
  @override
  Future<void> replaceAll(List<PlannedNotification> notifications) async {}
  @override
  Future<void> cancelAll() async {}
  @override
  Stream<String> get taps => const Stream.empty();
  @override
  Future<void> openSystemSettings() async {}
}

/// flutter_local_notifications を使う実装（iOS・Android）。
class LocalNotificationService implements NotificationService {
  final _plugin = FlutterLocalNotificationsPlugin();
  final _taps = StreamController<String>.broadcast();
  Future<void>? _ready;

  static const _details = NotificationDetails(
    iOS: DarwinNotificationDetails(threadIdentifier: 'events'),
    android: AndroidNotificationDetails(
      'events',
      '予定の通知',
      channelDescription: '予定の時刻や、その少し前に届く通知',
      importance: Importance.high,
      priority: Priority.high,
      // ステータスバーのアイコンは白一色なので、通知の中ではアプリの色を付ける
      color: Color(0xFF18A783),
    ),
  );

  Future<void> _init() async {
    await _plugin.initialize(
      settings: const InitializationSettings(
        // 許可は「通知を使う」をオンにしたときに聞く
        iOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
        ),
        // android/app/src/main/res/drawable/ic_notification.xml（白一色のアイコン）
        android: AndroidInitializationSettings('@drawable/ic_notification'),
      ),
      onDidReceiveNotificationResponse: (r) {
        final p = r.payload;
        if (p != null) _taps.add(p);
      },
    );
    final launch = await _plugin.getNotificationAppLaunchDetails();
    final p = launch?.notificationResponse?.payload;
    if (launch?.didNotificationLaunchApp == true && p != null) {
      // 聞き手が付いてから届ける
      scheduleMicrotask(() => _taps.add(p));
    }
  }

  Future<void> _ensureReady() => _ready ??= _init();

  IOSFlutterLocalNotificationsPlugin? get _ios => _plugin
      .resolvePlatformSpecificImplementation<
        IOSFlutterLocalNotificationsPlugin
      >();

  AndroidFlutterLocalNotificationsPlugin? get _android => _plugin
      .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >();

  NotificationPermission _of(bool? granted) => switch (granted) {
    true => NotificationPermission.granted,
    false => NotificationPermission.denied,
    null => NotificationPermission.unknown,
  };

  @override
  Future<NotificationPermission> requestPermission() async {
    await _ensureReady();
    final ios = _ios;
    if (ios != null) {
      return _of(
        await ios.requestPermissions(alert: true, badge: false, sound: true),
      );
    }
    final android = _android;
    if (android != null) {
      return _of(await android.requestNotificationsPermission());
    }
    return NotificationPermission.unknown;
  }

  @override
  Future<NotificationPermission> permission() async {
    await _ensureReady();
    final ios = _ios;
    if (ios != null) {
      final options = await ios.checkPermissions();
      return options == null
          ? NotificationPermission.unknown
          : _of(options.isEnabled);
    }
    final android = _android;
    if (android != null) return _of(await android.areNotificationsEnabled());
    return NotificationPermission.unknown;
  }

  @override
  Future<void> replaceAll(List<PlannedNotification> notifications) async {
    await _ensureReady();
    await _plugin.cancelAllPendingNotifications();
    for (final (i, n) in notifications.indexed) {
      await _plugin.zonedSchedule(
        id: i,
        // 決まった瞬間に鳴らすので、時刻は UTC で渡す（タイムゾーンのデータは不要）
        scheduledDate: tz.TZDateTime.from(n.fireAt.toUtc(), tz.UTC),
        notificationDetails: _details,
        androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
        title: n.title,
        body: n.body,
        payload: n.payload,
      );
    }
  }

  @override
  Future<void> cancelAll() async {
    await _ensureReady();
    await _plugin.cancelAllPendingNotifications();
  }

  @override
  Stream<String> get taps {
    unawaited(_ensureReady());
    return _taps.stream;
  }

  @override
  Future<void> openSystemSettings() async {
    await _ensureReady();
    await _plugin.openAppNotificationSettings();
  }

  void dispose() => _taps.close();
}
