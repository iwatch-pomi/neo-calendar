import 'dart:async';
import 'dart:convert';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../notification_planner.dart';
import '../notification_service.dart';
import '../notification_settings.dart';
import 'push_browser_base.dart';

/// 通知の登録などができなかったとき。[message] はそのまま画面に出せる。
class PushException implements Exception {
  const PushException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// サーバー（Cloud Functions の webPush）を呼ぶ。
typedef PushCall = Future<Map<Object?, Object?>> Function(
  Map<String, Object?> data,
);

Future<Map<Object?, Object?>> callWebPush(Map<String, Object?> data) async {
  try {
    final callable = FirebaseFunctions.instanceFor(region: 'asia-northeast1')
        .httpsCallable('webPush');
    final r = (await callable.call<Object?>(data)).data;
    return r is Map ? r : const {};
  } on FirebaseFunctionsException catch (e) {
    throw PushException(switch (e.code) {
      'unauthenticated' => 'サインインし直してください',
      // サーバーにまだ webPush がないとき（英語の NOT_FOUND が返る）
      'not-found' when (e.message ?? '').toUpperCase().contains('NOT') =>
        preparingMessage,
      'internal' || 'unknown' => '通信できませんでした。電波のよい所でもう一度お試しください',
      _ => e.message ?? '通知の設定を変えられませんでした',
    });
  } catch (_) {
    throw const PushException('通信できませんでした。電波のよい所でもう一度お試しください');
  }
}

const preparingMessage = 'Web 版の通知は準備中です';

/// Web 版の通知。時刻になったら、サーバーがこの端末に送る（画面を閉じていても届く）。
/// 端末に予約はできないので、ここでは「この端末に、この設定で送る」ことだけをサーバーに登録する。
class WebPushService implements RemoteNotificationService {
  WebPushService({
    required this.browser,
    required this.call,
    required this.uid,
    required this.prefs,
    String? openedDay,
    this._clock = DateTime.now,
  }) {
    browser.onOpen(_taps.add);
    // 通知から開いたとき（/?day=…）。聞き手が付いてから届ける
    if (openedDay != null) scheduleMicrotask(() => _taps.add(openedDay));
  }

  final PushBrowser browser;
  final PushCall call;
  final String uid;
  final SharedPreferences? prefs;
  final DateTime Function() _clock;
  // 聞き手が付くまでの分をためておけるよう、broadcast にしない
  final _taps = StreamController<String>();
  late final Stream<String> _tapStream = _taps.stream.asBroadcastStream();
  String? _publicKey;
  String? _endpoint;

  /// 最後に登録した内容と時刻。同じ内容なら、1日に1回だけ登録し直す
  /// （サーバーは、90日登録がない端末に送るのをやめる）。
  static const _key = 'webPushRegistered';
  static const _refresh = Duration(hours: 20);

  @override
  Future<String?> unavailableReason() async {
    if (!browser.supported) {
      return defaultTargetPlatform == TargetPlatform.iOS
          ? '通知を使うには、共有ボタンから「ホーム画面に追加」して、そのアイコンから開いてください（iOS 16.4 以降）。'
          : 'このブラウザでは通知を使えません。Chrome・Edge・Firefox の最新版で開いてください。';
    }
    try {
      await _loadKey();
      return null;
    } on PushException catch (e) {
      return e.message;
    }
  }

  Future<String> _loadKey() async {
    final known = _publicKey;
    if (known != null) return known;
    final key = (await call({'action': 'key'}))['publicKey'];
    if (key is! String || key.isEmpty) {
      throw const PushException(preparingMessage);
    }
    return _publicKey = key;
  }

  NotificationPermission _of(String value) => value == 'granted'
      ? NotificationPermission.granted
      : NotificationPermission.denied;

  @override
  Future<NotificationPermission> requestPermission() async =>
      _of(await browser.requestPermission());

  @override
  Future<NotificationPermission> permission() async => _of(browser.permission);

  @override
  Future<void> register(
    NotificationSettings settings, {
    bool force = false,
  }) async {
    if (!browser.supported || browser.permission != 'granted') return;
    final content = jsonEncode([uid, settings.toJson(), browser.timeZone]);
    if (!force && _isFresh(content)) return;
    final key = await _loadKey();
    final String subscription;
    try {
      subscription = await browser.subscribe(key);
    } catch (e) {
      debugPrint('通知の宛先を作れませんでした: $e');
      throw const PushException(
        'ブラウザの通知の登録に失敗しました。シークレットモードでないことと、通信を確かめて、もう一度お試しください',
      );
    }
    final decoded = jsonDecode(subscription) as Map<String, Object?>;
    await call({
      'action': 'register',
      'subscription': decoded,
      'settings': settings.toJson(),
      'timeZone': browser.timeZone,
    });
    _endpoint = decoded['endpoint'] as String?;
    await prefs?.setString(
      _key,
      jsonEncode({'content': content, 'at': _clock().toIso8601String()}),
    );
  }

  bool _isFresh(String content) {
    final raw = prefs?.getString(_key);
    if (raw == null) return false;
    try {
      final m = jsonDecode(raw) as Map<String, Object?>;
      final age = _clock().difference(DateTime.parse(m['at']! as String));
      return m['content'] == content && !age.isNegative && age < _refresh;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<void> sendTest(NotificationSettings settings) async {
    if (_endpoint == null) await register(settings, force: true);
    if (_endpoint == null) {
      throw const PushException('通知が許可されていません');
    }
    await call({'action': 'test', 'endpoint': _endpoint});
  }

  /// 予約はサーバーがするので、何もしない（設定は [register] で送る）。
  @override
  Future<void> replaceAll(List<PlannedNotification> notifications) async {}

  /// この端末に届かないようにする。サインアウトのときにも呼ぶ
  /// （先にブラウザの宛先をやめるので、サーバーに伝えられなくても、もう届かない）。
  @override
  Future<void> cancelAll() async {
    _endpoint = null;
    await prefs?.remove(_key);
    final endpoint = await browser.unsubscribe();
    if (endpoint.isEmpty) return;
    try {
      await call({'action': 'unregister', 'endpoint': endpoint});
    } on PushException catch (e) {
      // 次に送ったときに、サーバーが宛先のないことに気づいて消す
      debugPrint('通知の登録を消せませんでした: $e');
    }
  }

  @override
  Stream<String> get taps => _tapStream;

  /// ブラウザの設定の画面は、ページからは開けない。
  @override
  Future<void> openSystemSettings() async {}
}

/// 通知が止められているときの、許可のし方。
String pushPermissionSteps(TargetPlatform platform) => switch (platform) {
  TargetPlatform.android =>
    'ホーム画面のラボカレのアイコンを長押し →「アプリ情報」→「通知」をオンにしてください。\n'
        'Chrome で開いているときは、アドレス欄の左のマーク →「権限」→「通知」を許可にします。',
  TargetPlatform.iOS => 'iPhone の「設定」→「通知」→「ラボカレ」で、通知を許可してください。',
  _ => 'アドレス欄の左のマークを押し、「通知」を許可にしてから、このページを読み込み直してください。',
};
