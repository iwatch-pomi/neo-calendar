import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme.dart';
import '../../../core/tint_picker.dart';
import '../../../core/time_utils.dart';
import '../../../core/undo.dart';
import '../../../core/widgets.dart';
import '../../auth/auth_service.dart';
import '../addon.dart';
import '../ai/ai_models.dart';
import '../ai/ai_paywall.dart';
import '../ai/ai_providers.dart';
import 'google_calendar_controller.dart';
import 'google_calendar_remote.dart';
import 'google_calendar_sync.dart';

/// Googleカレンダー連携：Googleの予定を「ずらせない予定」として取り込む。
/// 「編集する」を選ぶと、ラボカレでの編集・削除をGoogleにも反映し、
/// ラボカレで作った予定をGoogleに追加することもできる。
class GoogleCalendarAddon extends CalendarAddon {
  const GoogleCalendarAddon();

  @override
  String get id => googleCalendarAddonId;
  @override
  String get name => 'Googleカレンダー連携';

  @override
  String get whereToUse => '「開く」で Google に接続すると、予定がホームとカレンダーに出ます';
  @override
  AiPlan? get requiredPlan => AiPlan.mini;
  @override
  String get tagline => 'Googleの予定を取り込んで同期（有料）';
  @override
  String get description =>
      'Googleカレンダーの予定を「ずらせない予定」として取り込みます。'
      '最初に「見るだけ」か「編集する」かを選べます。'
      '「編集する」なら、ラボカレで変えた時間やタイトル・削除がGoogleカレンダーにも反映され、'
      'ラボカレで作った予定をGoogleに追加することもできます（ずらせない予定だけ／ずらせる予定も）。'
      '有料プラン（ミニ 月150円から）で使えます。';
  @override
  IconData get icon => Icons.event_note_rounded;
  @override
  Color get color => NeoColors.light.primary;
  @override
  List<AddonPreview> get previews => const [
    AddonPreview(
      'assets/addon_previews/google_calendar_1.webp',
      'Googleの予定が「ずらせない予定」として並びます',
    ),
    AddonPreview(
      'assets/addon_previews/google_calendar_2.webp',
      '「編集する」なら、時間やタイトルの変更がGoogleにも反映されます',
    ),
    AddonPreview(
      'assets/addon_previews/google_calendar_3.webp',
      '取り込むカレンダーを選べます。アプリを開くたびに自動で同期',
    ),
  ];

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
    } on GoogleCalendarPlanRequired catch (e) {
      if (mounted) showMessage(context, e.message);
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
    final status = ref.watch(aiStatusProvider);
    final entitled = ref.watch(googleCalendarEntitledProvider);

    final children = <Widget>[
      Text(
        addon.description,
        style: TextStyle(color: neo.subtle, fontSize: 13, height: 1.6),
      ),
      const SectionLabel('AIアシスタントとの関係'),
      NeoCard(
        key: const ValueKey('gcal-ai-note'),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Icon(
                Icons.lock_outline_rounded,
                size: 18,
                color: neo.primary,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                googleEventsAiNote,
                style: TextStyle(color: neo.ink, fontSize: 12.5, height: 1.6),
              ),
            ),
          ],
        ),
      ),
    ];

    if (!entitled && status.isLoading && !status.hasValue) {
      children.add(
        const Padding(
          padding: EdgeInsets.all(32),
          child: Center(child: CircularProgressIndicator()),
        ),
      );
    } else if (!entitled) {
      children.add(
        _PlanLocked(
          connected: config.connected,
          failed: status.hasError && !status.hasValue,
          busy: _busy,
          onRetry: () => ref.read(aiStatusNotifierProvider).recheck(),
          onDisconnect: () => _confirmDisconnect(controller),
        ),
      );
    } else if (!supported) {
      children.add(
        NeoCard(
          margin: const EdgeInsets.only(top: 16),
          child: Text(
            kIsWeb
                ? 'Web 版の Googleカレンダー連携は、まだ設定が済んでいません。スマホのアプリで使えます。'
                : 'この端末の Googleカレンダー連携は、まだ設定が済んでいません。',
            style: TextStyle(color: neo.subtle),
          ),
        ),
      );
    } else if (!config.connected) {
      children.add(_modeSection(config, controller));
      if (config.mode == null) {
        children.add(
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              '選ぶと、Googleアカウントの接続に進めます。あとから変えることもできます。',
              style: TextStyle(color: neo.subtle, fontSize: 12),
            ),
          ),
        );
      } else {
        children.addAll([
          const SizedBox(height: 20),
          FilledButton.icon(
            onPressed: _busy
                ? null
                : () =>
                      _run(controller.connect, done: 'Googleカレンダーの予定を取り込みました'),
            icon: const Icon(Icons.link_rounded),
            label: const Text('Googleアカウントを接続'),
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(48),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'ラボカレのサインイン方法（Apple・メールなど）に関係なく、'
            '予定を取り込みたいGoogleアカウントを選べます。',
            style: TextStyle(color: neo.subtle, fontSize: 12),
          ),
        ]);
      }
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
        _modeSection(config, controller),
        if (config.canEdit) ..._editSettings(config, controller, calendars),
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
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  e is GoogleCalendarException && e.needsReauth
                      ? 'カレンダーの一覧を読み込むには、Googleの確認が必要です。'
                      : 'カレンダーの一覧を読み込めませんでした。接続し直してください。\n$e',
                  style: TextStyle(color: neo.subtle, fontSize: 12),
                ),
                if (ref.read(googleCalendarAuthorizerProvider).needsUserGesture)
                  TextButton(
                    key: const ValueKey('gcal-reload-calendars'),
                    onPressed: _busy
                        ? null
                        : () => _run(() async {
                            await controller.ensureAuthorized();
                            if (mounted) ref.invalidate(_calendarListProvider);
                          }),
                    child: const Text('Googleを確認して読み込む'),
                  ),
              ],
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
        const SectionLabel('取り込む予定の色'),
        NeoCard(
          key: const ValueKey('gcal-color'),
          margin: EdgeInsets.zero,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              EventTintPicker(
                value: config.importTint,
                onChanged: (t) {
                  if (!_busy) _run(() => controller.setImportTint(t));
                },
              ),
              const SizedBox(height: 8),
              Text(
                'Googleから取り込んだ予定（終日の予定も）をこの色で表示します。'
                '1件ずつ色を変えた予定はそのままです。色はラボカレの中だけで、Googleカレンダーの色は変わりません。',
                style: TextStyle(color: neo.subtle, fontSize: 12, height: 1.5),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        OutlinedButton.icon(
          onPressed: _busy
              ? null
              : () => _run(() async {
                  // Web：Google の確認が切れていたら、ここで取り直す
                  await controller.ensureAuthorized();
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
            '過去1週間〜2か月先の予定を取り込みます。終日の予定は、日付の上に「終日」として表示します。',
            kIsWeb
                ? 'ページを開いたときにも自動で同期します。Googleの確認は1時間ほどで切れるので、そのときは画面の上の「Googleと同期する」を押してください。'
                : 'アプリを開いたとき・アプリに戻ったときにも自動で同期します。',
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

  /// 見るだけか、編集するかを選ぶところ。
  Widget _modeSection(
    GoogleCalendarConfig config,
    GoogleCalendarController controller,
  ) {
    final neo = context.neo;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionLabel('Googleの予定の使い方'),
        if (config.mode == null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              config.connected
                  ? 'まず、Googleの予定をこのアプリで編集するか、見るだけにするかを選んでください。'
                        '選ぶまでは「見るだけ」として動きます。'
                  : 'まず、Googleの予定をこのアプリで編集するか、見るだけにするかを選んでください。',
              style: TextStyle(color: neo.ink, fontSize: 13, height: 1.6),
            ),
          ),
        for (final m in GoogleSyncMode.values)
          _ChoiceCard(
            key: ValueKey('gcal-mode-${m.name}'),
            icon: m == GoogleSyncMode.view
                ? Icons.visibility_outlined
                : Icons.edit_calendar_outlined,
            title: m.label,
            subtitle: m.description,
            selected: config.mode == m,
            onTap: _busy ? null : () => _chooseMode(config, controller, m),
          ),
      ],
    );
  }

  Future<void> _chooseMode(
    GoogleCalendarConfig config,
    GoogleCalendarController controller,
    GoogleSyncMode mode,
  ) async {
    if (config.mode == mode) return;
    if (config.connected && config.canEdit && mode == GoogleSyncMode.view) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('「見るだけ」にしますか？'),
          content: const Text(
            'ラボカレでの変更は、Googleカレンダーに反映されなくなります。'
            'ラボカレから追加した予定は、Googleカレンダーにもラボカレにもそのまま残ります'
            '（このあとは、別々の予定として扱います）。',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('キャンセル'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('見るだけにする'),
            ),
          ],
        ),
      );
      if (ok != true || !mounted) return;
    }
    await _run(
      () => controller.setMode(mode),
      done: config.connected ? '「${mode.label}」にしました' : null,
    );
  }

  /// 「編集する」のときの設定：Google に追加する予定と、追加先のカレンダー。
  List<Widget> _editSettings(
    GoogleCalendarConfig config,
    GoogleCalendarController controller,
    AsyncValue<List<GCalendar>> calendars,
  ) {
    final neo = context.neo;
    final writable = [...?calendars.value?.where((c) => c.writable)];
    final primary = writable.where((c) => c.primary).firstOrNull;
    final target =
        writable.where((c) => c.id == config.writeCalendar).firstOrNull ??
        primary ??
        writable.firstOrNull;
    return [
      const SectionLabel('ラボカレで作った予定をGoogleに追加'),
      for (final f in GoogleAddFilter.values)
        _ChoiceCard(
          key: ValueKey('gcal-add-${f.name}'),
          title: f.label,
          subtitle: f.description,
          selected: config.addFilter == f,
          onTap: _busy ? null : () => _chooseFilter(config, controller, f),
        ),
      if (config.addFilter != GoogleAddFilter.none) ...[
        const SizedBox(height: 4),
        NeoCard(
          margin: EdgeInsets.zero,
          padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
          child: Row(
            children: [
              Expanded(
                child: Text('追加先のカレンダー', style: TextStyle(color: neo.ink)),
              ),
              if (target == null)
                Text('読み込み中…', style: TextStyle(color: neo.subtle))
              else
                Flexible(
                  child: DropdownButton<String>(
                    key: const ValueKey('gcal-write-calendar'),
                    value: target.id,
                    isExpanded: true,
                    underline: const SizedBox.shrink(),
                    items: [
                      for (final c in writable)
                        DropdownMenuItem(
                          value: c.id,
                          child: Text(c.name, overflow: TextOverflow.ellipsis),
                        ),
                    ],
                    onChanged: _busy
                        ? null
                        : (id) {
                            if (id != null && id != target.id) {
                              _run(() => controller.setWriteCalendar(id));
                            }
                          },
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        Text(
          '新しく作った予定を追加します。追加した予定をラボカレで変えたり消したりすると、'
          'Googleカレンダーにも反映されます。',
          style: TextStyle(color: neo.subtle, fontSize: 12, height: 1.6),
        ),
      ],
    ];
  }

  Future<void> _chooseFilter(
    GoogleCalendarConfig config,
    GoogleCalendarController controller,
    GoogleAddFilter filter,
  ) async {
    if (config.addFilter == filter) return;
    final wider = filter.widerThan(config.addFilter);
    await _run(() => controller.setAddFilter(filter));
    if (!wider || !mounted) return;

    // 前からある今日以降の予定も追加するか確かめる
    final pending = await controller.pendingAdditions(filter);
    if (pending.isEmpty || !mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('今ある予定も追加しますか？'),
        content: Text(
          '今日以降の予定のうち、まだGoogleカレンダーに入っていない'
          '${pending.length}件を追加できます。追加しない場合は、これから作る予定だけを追加します。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('追加しない'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text('${pending.length}件を追加'),
          ),
        ],
      ),
    );
    if (ok == true && mounted) {
      await _run(
        () => controller.addExisting(pending),
        done: '${pending.length}件の予定をGoogleカレンダーに追加しました',
      );
    }
  }

  Future<void> _confirmDisconnect(GoogleCalendarController controller) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('接続を解除しますか？'),
        content: const Text(
          '取り込んだ予定はラボカレから消えます。Googleカレンダーの予定はそのまま残ります。'
          'ラボカレから追加した予定は、どちらにも残ります。',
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

/// 選択肢のカード（選んでいるものに印が付く）。
class _ChoiceCard extends StatelessWidget {
  const _ChoiceCard({
    super.key,
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
    this.icon,
  });

  final IconData? icon;
  final String title;
  final String subtitle;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final neo = context.neo;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: selected ? neo.primarySoft : neo.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(neo.r(14)),
          side: BorderSide(
            color: selected ? neo.primary : neo.grid,
            width: selected ? 1.5 : 1,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
            child: Row(
              children: [
                if (icon != null) ...[
                  Icon(icon, color: selected ? neo.primary : neo.subtle),
                  const SizedBox(width: 12),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          color: neo.ink,
                          fontWeight: FontWeight.w700,
                          fontSize: 15,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        style: TextStyle(
                          color: neo.subtle,
                          fontSize: 12,
                          height: 1.5,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Icon(
                  selected
                      ? Icons.radio_button_checked_rounded
                      : Icons.radio_button_off_rounded,
                  color: selected ? neo.primary : neo.subtle,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 有料プランに入っていないときの案内。
class _PlanLocked extends StatelessWidget {
  const _PlanLocked({
    required this.connected,
    required this.failed,
    required this.busy,
    required this.onRetry,
    required this.onDisconnect,
  });

  final bool connected;
  final bool failed;
  final bool busy;
  final VoidCallback onRetry;
  final VoidCallback onDisconnect;

  @override
  Widget build(BuildContext context) {
    final neo = context.neo;
    return NeoCard(
      margin: const EdgeInsets.only(top: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.lock_outline_rounded, color: neo.primary, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  failed ? 'プランを確認できませんでした' : '有料プランで使えます',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 15,
                    color: neo.ink,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            [
              if (failed) '通信できる場所で、もう一度お試しください。',
              if (connected) 'プランが終了したため、同期を止めています。取り込んだ予定はそのまま残ります。',
              'ミニ（${AiPlan.mini.priceYen}円/月）は Googleカレンダー連携だけのプランです。'
                  'ライト以上なら AIアシスタントも使えます。',
            ].join('\n'),
            style: TextStyle(color: neo.subtle, fontSize: 13, height: 1.6),
          ),
          const SizedBox(height: 12),
          FilledButton(
            key: const ValueKey('gcal-open-paywall'),
            onPressed: () => openPaywall(context),
            child: const Text('プランを見る'),
          ),
          TextButton(onPressed: onRetry, child: const Text('プランを確認し直す')),
          if (connected)
            TextButton(
              onPressed: busy ? null : onDisconnect,
              child: const Text('Googleアカウントの接続を解除'),
            ),
        ],
      ),
    );
  }
}
