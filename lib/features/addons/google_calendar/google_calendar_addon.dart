import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme.dart';
import '../../../core/time_utils.dart';
import '../../../core/undo.dart';
import '../../../core/widgets.dart';
import '../../auth/auth_service.dart';
import '../addon.dart';
import 'google_calendar_controller.dart';
import 'google_calendar_remote.dart';
import 'google_calendar_sync.dart';

/// Googleカレンダー連携：Googleの予定を「ずらせない予定」として取り込み、
/// NeoCalendar での編集・削除をGoogleにも反映する。
class GoogleCalendarAddon extends CalendarAddon {
  const GoogleCalendarAddon();

  @override
  String get id => googleCalendarAddonId;
  @override
  String get name => 'Googleカレンダー連携';
  @override
  String get tagline => 'Googleの予定を固定予定として取り込む';
  @override
  String get description =>
      'Googleカレンダーの予定を「ずらせない予定」として取り込みます。'
      'NeoCalendar で時間やタイトルを変えるとGoogleカレンダーにも反映され、'
      '削除するとGoogleカレンダーからも削除されます。'
      'NeoCalendar で作った予定はGoogleには書き込みません。';
  @override
  IconData get icon => Icons.event_note_rounded;
  @override
  Color get color => NeoColors.light.primary;

  @override
  Widget buildHome(BuildContext context) => const GoogleCalendarScreen();
}

final _calendarListProvider = FutureProvider.autoDispose<List<GCalendar>>(
  (ref) => ref.read(googleCalendarControllerProvider).listCalendars(),
);

class GoogleCalendarScreen extends ConsumerStatefulWidget {
  const GoogleCalendarScreen({super.key});

  @override
  ConsumerState<GoogleCalendarScreen> createState() =>
      _GoogleCalendarScreenState();
}

class _GoogleCalendarScreenState extends ConsumerState<GoogleCalendarScreen> {
  bool _busy = false;

  Future<void> _run(Future<void> Function() action, {String? done}) async {
    setState(() => _busy = true);
    try {
      await action();
      if (mounted && done != null) showMessage(context, done);
    } on GoogleCalendarException catch (e) {
      if (mounted) showMessage(context, 'Googleカレンダーのエラー：${e.message}');
    } catch (e) {
      if (mounted) showMessage(context, authErrorMessage(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final neo = context.neo;
    const addon = GoogleCalendarAddon();
    final supported = ref.watch(googleCalendarSupportedProvider);
    final config = ref.watch(googleCalendarConfigProvider);
    final controller = ref.read(googleCalendarControllerProvider);

    final children = <Widget>[
      Text(
        addon.description,
        style: TextStyle(color: neo.subtle, fontSize: 13, height: 1.6),
      ),
    ];

    if (!supported) {
      children.add(
        NeoCard(
          margin: const EdgeInsets.only(top: 16),
          child: Text(
            'この機能は iPhone 版で使えます（この画面では Googleアカウントに接続できません）。',
            style: TextStyle(color: neo.subtle),
          ),
        ),
      );
    } else if (!config.connected) {
      children.addAll([
        const SizedBox(height: 20),
        FilledButton.icon(
          onPressed: _busy
              ? null
              : () => _run(controller.connect, done: 'Googleカレンダーの予定を取り込みました'),
          icon: const Icon(Icons.link_rounded),
          label: const Text('Googleアカウントを接続'),
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
        ),
        const SizedBox(height: 8),
        Text(
          'NeoCalendar のサインイン方法（Apple・メールなど）に関係なく、'
          '予定を取り込みたいGoogleアカウントを選べます。',
          style: TextStyle(color: neo.subtle, fontSize: 12),
        ),
      ]);
    } else {
      final calendars = ref.watch(_calendarListProvider);
      children.addAll([
        const SectionLabel('接続中のアカウント'),
        NeoCard(
          margin: EdgeInsets.zero,
          padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
          child: Row(
            children: [
              Icon(Icons.account_circle_outlined, color: neo.subtle),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  config.account!,
                  style: TextStyle(color: neo.ink, fontWeight: FontWeight.w500),
                ),
              ),
              TextButton(
                onPressed: _busy ? null : () => _confirmDisconnect(controller),
                child: const Text('接続を解除'),
              ),
            ],
          ),
        ),
        SectionLabel(
          '取り込むカレンダー',
          trailing: _busy
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : null,
        ),
        calendars.when(
          loading: () => const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: CircularProgressIndicator()),
          ),
          error: (e, _) => NeoCard(
            margin: EdgeInsets.zero,
            child: Text(
              'カレンダーの一覧を読み込めませんでした。接続し直してください。\n$e',
              style: TextStyle(color: neo.subtle, fontSize: 12),
            ),
          ),
          data: (list) => NeoCard(
            margin: EdgeInsets.zero,
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (final (i, c) in list.indexed) ...[
                  if (i > 0) Divider(height: 1, indent: 16, color: neo.grid),
                  SwitchListTile(
                    value: config.calendars.contains(c.id),
                    onChanged: _busy
                        ? null
                        : (v) => _run(
                            () => controller.setCalendarSelected(c.id, v),
                          ),
                    title: Text(c.name),
                    subtitle: c.writable
                        ? (c.primary ? const Text('メインのカレンダー') : null)
                        : const Text('閲覧のみ（変更はGoogleに反映できません）'),
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        OutlinedButton.icon(
          onPressed: _busy
              ? null
              : () => _run(() async {
                  final n = await controller.syncNow();
                  if (mounted) {
                    showMessage(
                      this.context,
                      n == 0 ? '最新の状態です' : '$n件の予定を更新しました',
                    );
                  }
                }),
          icon: const Icon(Icons.sync_rounded),
          label: const Text('今すぐ同期'),
          style: OutlinedButton.styleFrom(
            minimumSize: const Size.fromHeight(44),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          [
            if (config.lastSync != null)
              '最終同期：${formatDateTime(config.lastSync!)}',
            '過去1週間〜2か月先の、時間の決まった予定を取り込みます（終日の予定は除く）。',
            'アプリを開いたとき・アプリに戻ったときにも自動で同期します。',
          ].join('\n'),
          style: TextStyle(color: neo.subtle, fontSize: 12, height: 1.6),
        ),
      ]);
    }

    return Scaffold(
      appBar: AppBar(title: Text(addon.name)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        children: children,
      ),
    );
  }

  Future<void> _confirmDisconnect(GoogleCalendarController controller) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('接続を解除しますか？'),
        content: const Text(
          '取り込んだ予定は NeoCalendar から消えます。Googleカレンダーの予定はそのまま残ります。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('キャンセル'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('解除する'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await _run(controller.disconnect, done: '接続を解除しました');
    }
  }
}
