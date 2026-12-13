import 'package:flutter/services.dart';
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

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (ref.read(notificationSettingsProvider).enabled) _checkPermission();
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
    await notifier.setEnabled(true);
    if (!mounted) return;
    setState(() => _permission = permission);
    if (permission == NotificationPermission.denied) {
      showMessage(context, '通知が許可されていません。端末の設定で通知をオンにしてください');
    }
  }

  @override
  Widget build(BuildContext context) {
    final neo = context.neo;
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
              onChanged: _setEnabled,
            ),
          ),
          if (settings.enabled &&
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
                    '端末の設定で、NeoCalendar の通知をオンにしてください。',
                    style: TextStyle(color: neo.subtle, fontSize: 13),
                  ),
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton(
                      onPressed: () => ref
                          .read(notificationServiceProvider)
                          .openSystemSettings()
                          .catchError((Object _) {}),
                      child: const Text('設定を開く'),
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (settings.enabled) ...[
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
            const SizedBox(height: 12),
            Text(
              '通知はこの端末に予約されます（$notificationWindowDays日先までの予定・最大'
              '$maxScheduledNotifications件。アプリを開くたびに予約し直します）。'
              'ずらした予定は新しい時刻で通知し、完了した予定・始めた予定は通知しません。',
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
    final minutes = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: (_) => _OffsetPicker(selected: value.offsets),
    );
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

/// 通知のタイミングを選ぶ（よく使う時間・自分で入力）。
class _OffsetPicker extends StatefulWidget {
  const _OffsetPicker({required this.selected});
  final List<int> selected;

  @override
  State<_OffsetPicker> createState() => _OffsetPickerState();
}

enum _Unit {
  minute('分前', 1),
  hour('時間前', 60),
  day('日前', 1440);

  const _Unit(this.label, this.factor);
  final String label;
  final int factor;
}

class _OffsetPickerState extends State<_OffsetPicker> {
  final _amount = TextEditingController();
  _Unit _unit = _Unit.minute;

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  int? get _custom {
    final n = int.tryParse(_amount.text);
    if (n == null || n <= 0) return null;
    final m = n * _unit.factor;
    return m <= maxOffsetMinutes ? m : null;
  }

  @override
  Widget build(BuildContext context) {
    final neo = context.neo;
    final custom = _custom;
    final taken = custom != null && widget.selected.contains(custom);
    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        0,
        20,
        20 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'いつ通知する？',
            style: TextStyle(
              color: neo.ink,
              fontSize: 17,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final o in notifyOffsetPresets)
                ChoiceChip(
                  key: ValueKey('notify-preset-$o'),
                  label: Text(offsetLabel(o)),
                  selected: widget.selected.contains(o),
                  onSelected: widget.selected.contains(o)
                      ? null
                      : (_) => Navigator.pop(context, o),
                ),
            ],
          ),
          const SizedBox(height: 20),
          Text('自分で入力', style: TextStyle(color: neo.subtle, fontSize: 12)),
          const SizedBox(height: 6),
          Row(
            children: [
              SizedBox(
                width: 80,
                child: TextField(
                  key: const ValueKey('notify-custom-amount'),
                  controller: _amount,
                  keyboardType: TextInputType.number,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(4),
                  ],
                  textAlign: TextAlign.center,
                  decoration: const InputDecoration(hintText: '45'),
                  onChanged: (_) => setState(() {}),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: SegmentedButton<_Unit>(
                  showSelectedIcon: false,
                  segments: [
                    for (final u in _Unit.values)
                      ButtonSegment(value: u, label: Text(u.label)),
                  ],
                  selected: {_unit},
                  onSelectionChanged: (v) => setState(() => _unit = v.single),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (_amount.text.isNotEmpty && custom == null)
            Text(
              '7日前までにしてください',
              style: TextStyle(color: neo.fixed, fontSize: 12),
            ),
          if (taken)
            Text(
              'すでに追加しています',
              style: TextStyle(color: neo.subtle, fontSize: 12),
            ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              key: const ValueKey('notify-custom-add'),
              onPressed: custom == null || taken
                  ? null
                  : () => Navigator.pop(context, custom),
              child: Text(
                custom == null ? '追加' : '「${offsetLabel(custom)}」を追加',
              ),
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
