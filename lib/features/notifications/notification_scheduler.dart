import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/time_utils.dart';
import '../../data/providers.dart';
import '../home_shell.dart';
import 'notification_planner.dart';
import 'notification_service.dart';
import 'notification_settings.dart';

/// 今の予定と設定から決めた、予約する通知（予定を読み込み中なら null）。
final notificationPlanProvider = Provider<List<PlannedNotification>?>((ref) {
  final settings = ref.watch(notificationSettingsProvider);
  if (!settings.enabled) return const [];
  final now = ref.read(clockProvider)();
  final today = dateOnly(now);
  // 予定ごとの通知は最大7日前なので、その分先の予定まで読む
  const days = notificationWindowDays + maxOffsetMinutes ~/ 1440 + 1;
  final blocks = ref
      .watch(rangeBlocksProvider((today, addDays(today, days))))
      .value;
  if (blocks == null) return null;
  return planNotifications(blocks: blocks, settings: settings, now: now);
});

/// 予定や設定が変わったら、端末に予約している通知を置き換える。
/// アプリに戻ってきたときも予約し直す（時間がたって次の通知が入るように）。
/// 通知を押してアプリを開いたら、その日のホームを出す。
class NotificationScheduler extends ConsumerStatefulWidget {
  const NotificationScheduler({super.key, required this.child});
  final Widget child;

  @override
  ConsumerState<NotificationScheduler> createState() =>
      _NotificationSchedulerState();
}

class _NotificationSchedulerState extends ConsumerState<NotificationScheduler>
    with WidgetsBindingObserver {
  List<PlannedNotification>? _applied;
  List<PlannedNotification>? _wanted;

  /// 最後の予約に失敗したか（同じ内容でもやり直す）。
  bool _failed = false;
  Timer? _debounce;

  /// 通知を使っているか（閉じるときには ref を読めないので、取っておく）。
  bool _enabled = false;
  Future<void> _queue = Future.value();
  StreamSubscription<String>? _taps;
  late final NotificationService _service;

  @override
  void initState() {
    super.initState();
    _service = ref.read(notificationServiceProvider);
    WidgetsBinding.instance.addObserver(this);
    if (_service case final RemoteNotificationService remote) {
      // Web 版：予約はサーバーがするので、設定だけを伝える
      ref.listenManual(notificationSettingsProvider, (_, _) {
        _debounce?.cancel();
        _debounce = Timer(const Duration(seconds: 1), () => _register(remote));
      }, fireImmediately: true);
    } else {
      ref.listenManual(notificationPlanProvider, (_, plan) {
        if (plan == null) return;
        _wanted = plan;
        _debounce?.cancel();
        _debounce = Timer(const Duration(milliseconds: 400), _apply);
      }, fireImmediately: true);
    }
    ref.listenManual(notificationSettingsProvider.select((s) => s.enabled), (
      _,
      enabled,
    ) {
      _enabled = enabled;
      if (enabled) _listenTaps();
    }, fireImmediately: true);
  }

  void _listenTaps() {
    if (_taps != null) return;
    _taps = _service.taps.listen((payload) {
      final day = dayFromPayload(payload);
      if (day == null || !mounted) return;
      ref.read(selectedDayProvider.notifier).set(day);
      ref.read(homeTabProvider.notifier).set(HomeTab.home);
      Navigator.of(context).popUntil((r) => r.isFirst);
    });
  }

  void _register(RemoteNotificationService remote) {
    if (!mounted) return;
    final settings = ref.read(notificationSettingsProvider);
    if (!settings.enabled) return;
    _queue = _queue.then((_) async {
      try {
        await remote.register(settings);
      } catch (e) {
        // 次に設定が変わったとき・アプリに戻ったときにやり直す
        debugPrint('通知を登録できませんでした: $e');
      }
    });
  }

  void _apply() {
    final wanted = _wanted;
    if (wanted == null || !mounted) return;
    if (!_failed && _applied != null && listEquals(_applied, wanted)) return;
    // 一度も予約していなくて、通知もオフなら、何もしない
    if (_applied == null &&
        wanted.isEmpty &&
        !ref.read(notificationSettingsProvider).enabled) {
      return;
    }
    _applied = wanted;
    _failed = false;
    _queue = _queue.then((_) async {
      try {
        await _service.replaceAll(wanted);
      } catch (e) {
        debugPrint('通知を予約できませんでした: $e');
        // 次に予定が変わったとき・アプリに戻ったときに、同じ内容でもやり直す
        if (identical(_applied, wanted)) _failed = true;
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      ref.invalidate(notificationPlanProvider);
      if (_service case final RemoteNotificationService remote) {
        _register(remote);
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _debounce?.cancel();
    _taps?.cancel();
    // サインアウトなどでホームを閉じたら、その人の予定の通知は取り消す
    if ((_applied?.isNotEmpty ?? false) ||
        (_service is RemoteNotificationService && _enabled)) {
      _queue.then((_) => _service.cancelAll()).catchError((Object e) {
        debugPrint('通知を取り消せませんでした: $e');
      });
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
