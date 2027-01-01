import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme.dart';
import '../../core/time_utils.dart';
import '../../core/undo.dart';
import '../../core/widgets.dart';
import '../addons/addon_registry.dart';
import '../addons/google_calendar/google_calendar_sync.dart';
import '../addons/routine/routine_logic.dart';
import 'notification_planner.dart';
import 'notification_scheduler.dart';
import 'notification_service.dart';
import 'notification_settings.dart';
import 'notify_picker.dart';
import 'web_push/web_push_service.dart';

/// 設定の一覧に出す、通知の設定の要約。
String notificationSummary(NotificationSettings s) {
  if (!s.enabled) return 'オフ';
  final on = [
    for (final c in NotifyCategory.values)
      if (s.of(c).active) c,
  ];
  if (on.isEmpty) return 'オン（通知する予定なし）';
  return 'オン · ${on.map((c) => c.label.replaceAll(RegExp(r'（.*）'), '')).join('・')}';
}

/// 通知の設定：通知を使うか、予定の種類ごとに通知するか・いつ通知するか。
class NotificationSettingsScreen extends ConsumerStatefulWidget {
  const NotificationSettingsScreen({super.key});

  @override
  ConsumerState<NotificationSettingsScreen> createState() =>
      _NotificationSettingsScreenState();
}

class _NotificationSettingsScreenState
    extends ConsumerState<NotificationSettingsScreen>
    with WidgetsBindingObserver {
  NotificationPermission _permission = NotificationPermission.unknown;

  /// Web 版：通知を使えない理由（使えるなら null）。
  String? _unavailable;

  /// Web 版：使えるかどうかの確認中・登録中・テストの通知を送っているところ。
  bool _busy = false;

  /// Web 版の通知（サーバーから送る）。スマホのアプリでは null。
  RemoteNotificationService? get _remote =>
      switch (ref.read(notificationServiceProvider)) {
        final RemoteNotificationService s => s,
        _ => null,
      };

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (ref.read(notificationSettingsProvider).enabled) _checkPermission();
    if (_remote != null) {
      _busy = true;
      _checkAvailable();
    }
  }

  Future<void> _checkAvailable() async {
    final reason = await _remote?.unavailableReason();
    if (!mounted) return;
    setState(() {
      _unavailable = reason;
      _busy = false;
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // 設定アプリで許可を変えて戻ってきたとき
    if (state == AppLifecycleState.resumed &&
        ref.read(notificationSettingsProvider).enabled) {
      _checkPermission();
    }
  }

  Future<void> _checkPermission() async {
    try {
      final p = await ref.read(notificationServiceProvider).permission();
      if (mounted) setState(() => _permission = p);
    } catch (e) {
      debugPrint('通知の許可を確かめられませんでした: $e');
    }
  }

  Future<void> _setEnabled(bool enabled) async {
    final notifier = ref.read(notificationSettingsProvider.notifier);
    final service = ref.read(notificationServiceProvider);
    if (!enabled) {
      await notifier.setEnabled(false);
      try {
        await service.cancelAll();
      } catch (e) {
        debugPrint('通知を取り消せませんでした: $e');
      }
      return;
    }
    var permission = NotificationPermission.unknown;
    try {
      permission = await service.requestPermission();
    } catch (e) {
      debugPrint('通知の許可を求められませんでした: $e');
    }
    if (service case final RemoteNotificationService remote
        when permission == NotificationPermission.granted) {
      // 登録できたときだけオンにする（オンなのに届かない、とならないように）
      setState(() => _busy = true);
      try {
        await remote.register(
          ref.read(notificationSettingsProvider).copyWith(enabled: true),
          force: true,
        );
      } on PushException catch (e) {
        if (mounted) showMessage(context, e.message);
        return;
      } finally {
        if (mounted) setState(() => _busy = false);
      }
    }
    await notifier.setEnabled(true);
    if (!mounted) return;
    setState(() => _permission = permission);
    if (permission == NotificationPermission.denied) {
      showMessage(context, '通知が許可されていません。端末の設定で通知をオンにしてください');
    }
  }

  Future<void> _sendTest() async {
    setState(() => _busy = true);
    try {
      await _remote?.sendTest(ref.read(notificationSettingsProvider));
      if (mounted) showMessage(context, 'テストの通知を送りました。数秒で届きます');
    } on PushException catch (e) {
      if (mounted) showMessage(context, e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final neo = context.neo;
    final web = _remote != null;
    final unavailable = _unavailable;
    final settings = ref.watch(notificationSettingsProvider);
    final notifier = ref.read(notificationSettingsProvider.notifier);
    final plan = ref.watch(notificationPlanProvider);
    final googleOn = ref.watch(addonIsEnabledProvider(googleCalendarAddonId));
    final routineOn = ref.watch(addonIsEnabledProvider(routineAddonId));

    return Scaffold(
      appBar: AppBar(title: const Text('通知')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
        children: [
          NeoCard(
            margin: const EdgeInsets.only(top: 8),
            padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
            child: SwitchListTile(
              key: const ValueKey('notify-enabled'),
              contentPadding: EdgeInsets.zero,
              title: const Text(
                '予定の通知',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              subtitle: const Text('予定の時刻や、その少し前にお知らせします'),
              value: settings.enabled,
              // 使えないときも、オフにはできる
              onChanged: (_busy || unavailable != null) && !settings.enabled
                  ? null
                  : _setEnabled,
            ),
          ),
          if (unavailable != null) ...[
            const SizedBox(height: 8),
            NeoCard(
              key: const ValueKey('notify-unavailable'),
              margin: EdgeInsets.zero,
              child: Text(
                unavailable,
                style: TextStyle(color: neo.ink, fontSize: 13, height: 1.6),
              ),
            ),
          ],
          if (settings.enabled &&
              unavailable == null &&
              _permission == NotificationPermission.denied) ...[
            const SizedBox(height: 8),
            NeoCard(
              margin: EdgeInsets.zero,
              color: neo.fixedFill,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '通知が許可されていません',
                    style: TextStyle(
                      color: neo.ink,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    web
                        ? pushPermissionSteps(defaultTargetPlatform)
                        : '端末の設定で、ラボカレの通知をオンにしてください。',
                    style: TextStyle(
                      color: neo.subtle,
                      fontSize: 13,
                      height: 1.6,
                    ),
                  ),
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton(
                      onPressed: web
                          ? (_busy ? null : () => _setEnabled(true))
                          : () => ref
                                .read(notificationServiceProvider)
                                .openSystemSettings()
                                .catchError((Object _) {}),
                      child: Text(web ? 'もう一度ためす' : '設定を開く'),
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (settings.enabled && unavailable == null) ...[
            const SectionLabel('予定の種類ごとの通知'),
            for (final c in NotifyCategory.values)
              _CategoryCard(
                category: c,
                value: settings.of(c),
                note: switch (c) {
                  NotifyCategory.google when !googleOn =>
                    'アドオン「Googleカレンダー連携」をオンにすると使えます',
                  NotifyCategory.google =>
                    'Googleカレンダーのアプリからも通知が届くときは、オフにすると二重になりません',
                  NotifyCategory.routine when !routineOn =>
                    'アドオン「ルーティン（時間割）」をオンにすると使えます',
                  _ => null,
                },
                onChanged: (v) => notifier.setCategory(c, v),
              ),
            const SectionLabel('次の通知'),
            _UpcomingList(plan: plan),
            if (web && _permission != NotificationPermission.denied)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  key: const ValueKey('notify-test'),
                  onPressed: _busy || unavailable != null ? null : _sendTest,
                  icon: const Icon(Icons.send_rounded, size: 18),
                  label: const Text('テストの通知を送る'),
                ),
              ),
            const SizedBox(height: 12),
            Text(
              '${web ? 'このブラウザを閉じていても届きます。圏外や省電力のときは、遅れることがあります。' : '通知はこの端末に予約されます（$notificationWindowDays日先までの予定・最大'
                        '$maxScheduledNotifications件。アプリを開くたびに予約し直します）。'}'
              'ずらした予定は新しい時刻で通知し、完了した予定・始めた予定は通知しません。'
              '予定ごと（ルーティンごと）の通知は、予定の編集画面の「通知」で決められます。',
              style: TextStyle(color: neo.subtle, fontSize: 12, height: 1.6),
            ),
          ],
        ],
      ),
    );
  }
}

class _CategoryCard extends StatelessWidget {
  const _CategoryCard({
    required this.category,
    required this.value,
    required this.onChanged,
    this.note,
  });

  final NotifyCategory category;
  final CategoryNotify value;
  final ValueChanged<CategoryNotify> onChanged;
  final String? note;

  Future<void> _add(BuildContext context) async {
    final minutes = await showOffsetPicker(context, selected: value.offsets);
    if (minutes == null) return;
    onChanged(value.copyWith(offsets: [...value.offsets, minutes]));
  }

  @override
  Widget build(BuildContext context) {
    final neo = context.neo;
    final c = category;
    final full = value.offsets.length >= maxOffsetsPerCategory;
    return NeoCard(
      key: ValueKey('notify-${c.name}'),
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(c.icon, size: 20, color: neo.subtle),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      c.label,
                      style: TextStyle(
                        color: neo.ink,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      c.hint,
                      style: TextStyle(color: neo.subtle, fontSize: 12),
                    ),
                  ],
                ),
              ),
              Switch(
                key: ValueKey('notify-${c.name}-switch'),
                value: value.enabled,
                onChanged: (v) => onChanged(value.copyWith(enabled: v)),
              ),
            ],
          ),
          if (value.enabled) ...[
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.only(left: 32, right: 8),
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final o in value.offsets)
                    InputChip(
                      key: ValueKey('notify-${c.name}-$o'),
                      label: Text(offsetLabel(o)),
                      onDeleted: () => onChanged(
                        value.copyWith(
                          offsets: [
                            for (final x in value.offsets)
                              if (x != o) x,
                          ],
                        ),
                      ),
                    ),
                  if (!full)
                    ActionChip(
                      key: ValueKey('notify-${c.name}-add'),
                      avatar: const Icon(Icons.add_rounded, size: 18),
                      label: const Text('追加'),
                      onPressed: () => _add(context),
                    ),
                ],
              ),
            ),
            if (value.offsets.isEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(32, 6, 8, 0),
                child: Text(
                  '「追加」から、いつ通知するかを選んでください',
                  style: TextStyle(color: neo.fixed, fontSize: 12),
                ),
              ),
          ],
          if (note != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(32, 8, 8, 0),
              child: Text(
                note!,
                style: TextStyle(color: neo.subtle, fontSize: 12, height: 1.5),
              ),
            ),
        ],
      ),
    );
  }
}

class _UpcomingList extends StatelessWidget {
  const _UpcomingList({required this.plan});
  final List<PlannedNotification>? plan;

  @override
  Widget build(BuildContext context) {
    final neo = context.neo;
    final list = plan;
    if (list == null) {
      return const Padding(
        padding: EdgeInsets.all(12),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (list.isEmpty) {
      return NeoCard(
        margin: EdgeInsets.zero,
        child: Text(
          '通知する予定はまだありません',
          style: TextStyle(color: neo.subtle, fontSize: 13),
        ),
      );
    }
    return NeoCard(
      margin: EdgeInsets.zero,
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        children: [
          for (final n in list.take(3))
            ListTile(
              dense: true,
              leading: Icon(
                Icons.notifications_none_rounded,
                color: neo.primary,
              ),
              title: Text(
                n.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Text('${formatDateTime(n.fireAt)} · ${n.body}'),
            ),
          if (list.length > 3)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(
                'ほか ${list.length - 3}件',
                style: TextStyle(color: neo.subtle, fontSize: 12),
              ),
            ),
        ],
      ),
    );
  }
}
