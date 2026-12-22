import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/messenger.dart';
import '../../../core/theme.dart';
import '../../../core/time_utils.dart';
import '../../../core/undo.dart';
import '../../../core/widgets.dart';
import '../../../data/change_set.dart';
import '../../../data/models.dart';
import '../../../data/providers.dart';
import '../../calendar/calendar_actions.dart';
import 'ai_models.dart';
import 'ai_paywall.dart';
import 'ai_providers.dart';
import 'ai_settings_screen.dart';

Future<void> openAiChat(BuildContext context, {String? initialText}) =>
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => AiChatScreen(initialText: initialText),
      ),
    );

/// チャットの1件。
class _Entry {
  _Entry.user(this.text) : role = 'user', items = const [], meta = null;
  _Entry.note(this.text) : role = 'note', items = const [], meta = null;
  _Entry.assistant(this.text, {this.items = const [], this.inverse, this.meta})
    : role = 'assistant';
  _Entry.error(this.text) : role = 'error', items = const [], meta = null;

  final String role;
  final String text;
  final List<AiChangeItem> items;

  /// 追加した予定（[items] の番号 → 予定）。ずらせる／ずらせないを切り替えるのに使う。
  Map<int, Block> created = {};

  /// 変更を取り消す差分（このアプリで反映したものだけ。前回までの履歴には無い）。
  ChangeSet? inverse;
  bool undone = false;

  /// 「Haiku・今日のAIの2%」など。
  final String? meta;
}

/// AIチャット秘書：話しかけるだけで、予定を作る・ずらす・振り返る。
class AiChatScreen extends ConsumerStatefulWidget {
  const AiChatScreen({super.key, this.initialText});

  /// 入力欄に最初から入れておく文（ホームのおすすめから開いたとき）。
  final String? initialText;

  @override
  ConsumerState<AiChatScreen> createState() => _AiChatScreenState();
}

class _AiChatScreenState extends ConsumerState<AiChatScreen> {
  final _input = TextEditingController();
  final _scroll = ScrollController();
  final _entries = <_Entry>[];
  bool _loaded = false;
  bool _busy = false;
  bool _interrupt = false;

  /// 下のタブから開いていて、データを送ることに同意しなかった。
  bool _declined = false;

  @override
  void initState() {
    super.initState();
    _input.text = widget.initialText ?? '';
    WidgetsBinding.instance.addPostFrameCallback((_) => _start());
  }

  @override
  void dispose() {
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    if (!await ensureAiConsent(context, ref)) {
      if (!mounted) return;
      // 画面として開いたときは閉じる。下のタブのときは、同意の案内を出す
      if (Navigator.of(context).canPop()) {
        Navigator.of(context).pop();
      } else {
        setState(() => _declined = true);
      }
      return;
    }
    if (_declined) setState(() => _declined = false);
    if (!mounted) return;
    try {
      final history = await ref.read(aiStoreProvider).recentMessages();
      _entries.addAll([
        for (final m in history)
          if (m.isActivity)
            _Entry.note(activityText(m.content))
          else if (m.role == 'user')
            _Entry.user(m.content)
          else
            _Entry.assistant(m.content),
      ]);
    } catch (_) {
      // 履歴を読めなくても、チャットは使える
    }
    if (!mounted) return;
    setState(() => _loaded = true);
    _scrollToEnd();
  }

  void _scrollToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(
          _scroll.position.maxScrollExtent,
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _send([String? text]) async {
    final message = (text ?? _input.text).trim();
    if (message.isEmpty || _busy) return;
    final config = ref.read(aiConfigProvider);
    final status = ref.read(aiStatusProvider).value;
    final interrupt = _interrupt;
    // 返事を待つあいだに画面を閉じても、AI が作った変更はカレンダーに入れる
    // （閉じたあとは ref を使えないので、先に取っておく）
    final service = ref.read(aiServiceProvider);
    final actions = ref.read(calendarActionsProvider);
    final notifier = ref.read(aiStatusProvider.notifier);
    setState(() {
      _busy = true;
      _entries.add(_Entry.user(interrupt ? '⚡割り込み：$message' : message));
      if (text == null) _input.clear();
    });
    _scrollToEnd();
    try {
      final mode = status != null && !status.canUse(config.mode)
          ? (status.modes.isEmpty ? AiMode.save : status.modes.last)
          : config.mode;
      final result = await service.chat(
        message: message,
        mode: mode,
        tone: config.tone,
        interrupt: interrupt ? config.interrupt : null,
        prefs: config.interrupt,
      );
      // 追加する予定は、設定の種類（ずらせる／ずらせない）にそろえる
      final created = createdByAi(result.items, result.changes.upsertBlocks);
      final kind = config.newBlockKind;
      final createdIds = {for (final b in created.values) b.id};
      final changes = ChangeSet(
        upsertBlocks: [
          for (final b in result.changes.upsertBlocks)
            createdIds.contains(b.id) ? b.copyWith(kind: kind) : b,
        ],
        deleteBlockIds: result.changes.deleteBlockIds,
        upsertTodos: result.changes.upsertTodos,
        deleteTodoIds: result.changes.deleteTodoIds,
      );
      ChangeSet? inverse;
      if (!changes.isEmpty) {
        inverse = await actions.apply(changes);
      }
      if (result.usage != null) {
        notifier.setUsage(result.usage!);
      }
      final meta = result.local
          ? 'アプリで処理（AIの使用量は減っていません）'
          : [
              ?result.model,
              if (result.costPercent > 0)
                '今日のAIの${formatAiPercent(result.costPercent)}%',
            ].join('・');
      if (!mounted) {
        if (!changes.isEmpty) showGlobalMessage('AIが予定を変えました：${result.reply}');
        return;
      }
      setState(() {
        _entries.add(
          _Entry.assistant(
              result.reply,
              items: result.items,
              inverse: inverse,
              meta: meta,
            )
            ..created = {
              for (final e in created.entries)
                e.key: e.value.copyWith(kind: kind),
            },
        );
        _interrupt = false;
      });
    } on AiException catch (e) {
      if (!mounted) return;
      setState(() => _entries.add(_Entry.error(e.message)));
      // サーバーが「プランなし」と言ったら、アプリが覚えているプランも読み直す
      if (e.needsPlan || e.reason == 'budget') ref.invalidate(aiStatusProvider);
      if (e.needsPlan) await openPaywall(context);
    } catch (e) {
      debugPrint('AIの返事を反映できませんでした: $e');
      if (!mounted) return;
      setState(() => _entries.add(_Entry.error('うまくいきませんでした。もう一度お試しください')));
    } finally {
      if (mounted) {
        setState(() => _busy = false);
        _scrollToEnd();
      }
    }
  }

  /// AIが追加した予定の、ずらせる／ずらせないを切り替える。
  Future<void> _toggleKind(_Entry entry, int index) async {
    final made = entry.created[index];
    if (made == null || entry.undone) return;
    final day = dateOnly(made.start);
    final current =
        (await ref
                .read(repositoryProvider)
                .getBlocks(addDays(day, -1), addDays(day, 2)))
            .where((b) => b.id == made.id)
            .firstOrNull;
    if (!mounted) return;
    if (current == null) {
      showMessage(context, 'この予定は見つかりませんでした（削除されたか、日付が変わりました）');
      return;
    }
    final kind = current.isFixed ? BlockKind.flex : BlockKind.fixed;
    await ref
        .read(calendarActionsProvider)
        .apply(ChangeSet(upsertBlocks: [current.copyWith(kind: kind)]));
    if (!mounted) return;
    setState(() => entry.created[index] = current.copyWith(kind: kind));
    showMessage(
      context,
      '「${current.title}」を${kind == BlockKind.fixed ? 'ずらせない予定' : 'ずらせる予定'}にしました',
    );
  }

  Future<void> _undo(_Entry entry) async {
    final inverse = entry.inverse;
    if (inverse == null || entry.undone) return;
    final store = ref.read(aiStoreProvider);
    try {
      await ref.read(calendarActionsProvider).apply(inverse);
    } catch (e) {
      debugPrint('元に戻せませんでした: $e');
      if (mounted) showMessage(context, saveFailedMessage);
      return;
    }
    final first = entry.items.isEmpty ? '' : '「${entry.items.first.title}」';
    final rest = entry.items.length > 1 ? 'ほか${entry.items.length - 1}件' : '';
    final note =
        '$activityPrefixユーザーが画面の［元に戻す］で、AIの変更（$first$rest）を取り消した。'
        '取り消した予定は、ユーザーがもう一度はっきり頼まない限り入れ直さないこと。';
    // AI が次の依頼で読めるように、履歴に残す（残せなくても取り消しはできている）
    await store.addActivity(note).catchError((_) {});
    if (!mounted) return;
    setState(() {
      entry.undone = true;
      _entries.add(_Entry.note(activityText(note)));
    });
    _scrollToEnd();
  }

  @override
  Widget build(BuildContext context) {
    final neo = context.neo;
    final status = ref.watch(aiStatusProvider);
    final config = ref.watch(aiConfigProvider);
    final plan = status.value?.plan ?? AiPlan.none;

    if (_declined) {
      return Scaffold(
        appBar: AppBar(title: const Text('AIアシスタント')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'AIアシスタントを使うには、予定などを AI の処理のために送ることへの同意が必要です。',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: neo.subtle, height: 1.6),
                ),
                const SizedBox(height: 16),
                FilledButton(onPressed: _start, child: const Text('内容を確認する')),
              ],
            ),
          ),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('AIアシスタント'),
            Text(
              status.when(
                data: (s) => s.plan.hasAi
                    ? '${s.plan.label}・${s.usage.label}'
                    : s.plan.isPaid
                    ? 'ライト以上のプランで使えます'
                    : '有料プランで使えます',
                loading: () => '確認しています…',
                error: (e, _) => 'プランを確認できませんでした',
              ),
              key: const ValueKey('ai-usage'),
              style: TextStyle(fontSize: 12, color: neo.subtle),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'AIアシスタントの設定',
            icon: const Icon(Icons.tune_rounded),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const AiSettingsScreen()),
            ),
          ),
        ],
      ),
      body: !_loaded || status.isLoading
          ? const Center(child: CircularProgressIndicator())
          : !plan.hasAi
          ? _Locked(plan: plan, onRetry: () => ref.invalidate(aiStatusProvider))
          : Column(
              children: [
                Expanded(
                  child: _entries.isEmpty
                      ? _Empty(onPick: (t) => _input.text = t)
                      : ListView.builder(
                          controller: _scroll,
                          padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
                          itemCount: _entries.length + (_busy ? 1 : 0),
                          itemBuilder: (context, i) => i == _entries.length
                              ? const _Thinking()
                              : _Bubble(
                                  entry: _entries[i],
                                  onUndo: () => _undo(_entries[i]),
                                  onToggleKind: (n) =>
                                      _toggleKind(_entries[i], n),
                                ),
                        ),
                ),
                _Composer(
                  controller: _input,
                  busy: _busy,
                  interrupt: _interrupt,
                  config: config,
                  status: status.value,
                  onInterrupt: (v) => setState(() => _interrupt = v),
                  onQuick: _send,
                  onSend: () => _send(),
                ),
              ],
            ),
    );
  }
}

class _Locked extends StatelessWidget {
  const _Locked({required this.plan, required this.onRetry});
  final AiPlan plan;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final neo = context.neo;
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Icon(Icons.auto_awesome_rounded, size: 48, color: neo.primary),
        const SizedBox(height: 12),
        Text(
          plan.isPaid ? 'AIアシスタントはライト以上で使えます' : 'AIアシスタントは有料プランで使えます',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w700,
            color: neo.ink,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          '「明日 資料作成2時間」「今日の残りを組み直して」のように'
          '話しかけるだけで、AIが予定を組み立てます。ずらせない予定は動かしません。',
          textAlign: TextAlign.center,
          style: TextStyle(color: neo.subtle, height: 1.6, fontSize: 13),
        ),
        const SizedBox(height: 20),
        FilledButton(
          key: const ValueKey('ai-open-paywall'),
          onPressed: () => openPaywall(context),
          child: const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Text('プランを見る'),
          ),
        ),
        TextButton(onPressed: onRetry, child: const Text('プランを確認し直す')),
      ],
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.onPick});
  final ValueChanged<String> onPick;

  static const _examples = [
    '明日の10時から資料作成2時間',
    '受信箱のToDoを今日の空き時間に入れて',
    '今日の残りを組み直して',
    '直近2週間の時間の使い方を分析して',
  ];

  @override
  Widget build(BuildContext context) {
    final neo = context.neo;
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Text(
          'やりたいことを送ってください。ずらせない予定はそのままに、'
          'ずらせる予定とToDoを15分単位で組み立てます。変更は［元に戻す］で取り消せます。',
          style: TextStyle(color: neo.subtle, height: 1.6, fontSize: 13),
        ),
        const SizedBox(height: 12),
        for (final e in _examples)
          NeoCard(
            onTap: () => onPick(e),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Text(e, style: TextStyle(color: neo.ink)),
          ),
      ],
    );
  }
}

class _Thinking extends StatelessWidget {
  const _Thinking();

  @override
  Widget build(BuildContext context) {
    final neo = context.neo;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          const SizedBox(
            width: 16,
            height: 16,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          const SizedBox(width: 10),
          Text('考えています…', style: TextStyle(color: neo.subtle)),
        ],
      ),
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({
    required this.entry,
    required this.onUndo,
    required this.onToggleKind,
  });
  final _Entry entry;
  final VoidCallback onUndo;
  final ValueChanged<int> onToggleKind;

  @override
  Widget build(BuildContext context) {
    final neo = context.neo;
    if (entry.role == 'note') {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Text(
          entry.text,
          textAlign: TextAlign.center,
          style: TextStyle(color: neo.subtle, fontSize: 11.5),
        ),
      );
    }
    final mine = entry.role == 'user';
    final error = entry.role == 'error';
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * 0.82,
        ),
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 4),
          padding: const EdgeInsets.fromLTRB(12, 9, 12, 9),
          decoration: BoxDecoration(
            color: mine
                ? neo.primary
                : error
                ? const Color(0xFFFDECEA)
                : neo.card,
            borderRadius: BorderRadius.circular(14),
            border: mine ? null : neo.outline,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                entry.text,
                style: TextStyle(
                  color: mine
                      ? Colors.white
                      : error
                      ? const Color(0xFFB3261E)
                      : neo.ink,
                  height: 1.5,
                ),
              ),
              if (entry.items.isNotEmpty) ...[
                const SizedBox(height: 8),
                _ResultCard(
                  entry: entry,
                  onUndo: onUndo,
                  onToggleKind: onToggleKind,
                ),
              ],
              if (entry.meta != null && entry.meta!.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  entry.meta!,
                  style: TextStyle(fontSize: 10.5, color: neo.subtle),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _ResultCard extends StatelessWidget {
  const _ResultCard({
    required this.entry,
    required this.onUndo,
    required this.onToggleKind,
  });
  final _Entry entry;
  final VoidCallback onUndo;
  final ValueChanged<int> onToggleKind;

  @override
  Widget build(BuildContext context) {
    final neo = context.neo;
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 6, 4, 4),
      decoration: BoxDecoration(
        color: neo.primarySoft,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final (n, i) in entry.items.indexed)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '${i.kindLabel}　${formatDayShortWithWeekday(i.start)} ${formatRange(i.start, i.end)}　${i.title}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        color: neo.ink,
                        decoration: entry.undone
                            ? TextDecoration.lineThrough
                            : null,
                      ),
                    ),
                  ),
                  if (entry.created[n] case final made? when !entry.undone)
                    Padding(
                      padding: const EdgeInsets.only(left: 6, right: 4),
                      child: _KindChip(
                        key: ValueKey('ai-kind-$n'),
                        fixed: made.isFixed,
                        onTap: () => onToggleKind(n),
                      ),
                    ),
                ],
              ),
            ),
          if (entry.inverse != null)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: entry.undone ? null : onUndo,
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                ),
                child: Text(entry.undone ? '取り消しました' : '元に戻す'),
              ),
            ),
        ],
      ),
    );
  }
}

/// 追加した予定の種類。タップで、ずらせる／ずらせないを切り替える。
class _KindChip extends StatelessWidget {
  const _KindChip({super.key, required this.fixed, required this.onTap});
  final bool fixed;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final neo = context.neo;
    return Tooltip(
      message: 'タップで、ずらせる／ずらせないを切り替え',
      child: Material(
        color: neo.card,
        shape: StadiumBorder(side: BorderSide(color: neo.line)),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  fixed ? Icons.lock_rounded : Icons.swap_vert_rounded,
                  size: 13,
                  color: fixed ? neo.subtle : neo.primary,
                ),
                const SizedBox(width: 3),
                Text(
                  fixed ? 'ずらせない' : 'ずらせる',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: fixed ? neo.subtle : neo.primary,
                  ),
                ),
                const SizedBox(width: 2),
                Icon(Icons.unfold_more_rounded, size: 12, color: neo.subtle),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Composer extends ConsumerWidget {
  const _Composer({
    required this.controller,
    required this.busy,
    required this.interrupt,
    required this.config,
    required this.status,
    required this.onInterrupt,
    required this.onQuick,
    required this.onSend,
  });

  final TextEditingController controller;
  final bool busy;
  final bool interrupt;
  final AiConfig config;
  final AiStatus? status;
  final ValueChanged<bool> onInterrupt;
  final ValueChanged<String> onQuick;
  final VoidCallback onSend;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final neo = context.neo;
    return Material(
      color: neo.card,
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Divider(height: 1, color: neo.line),
            SizedBox(
              height: 44,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(10, 6, 10, 2),
                children: [
                  for (final q in config.quickActions)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ActionChip(
                        label: Text(q),
                        visualDensity: VisualDensity.compact,
                        onPressed: busy ? null : () => onQuick(q),
                      ),
                    ),
                ],
              ),
            ),
            SizedBox(
              height: 40,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                children: [
                  FilterChip(
                    key: const ValueKey('ai-interrupt'),
                    avatar: Icon(
                      Icons.bolt_rounded,
                      size: 16,
                      color: interrupt ? neo.primary : neo.subtle,
                    ),
                    label: const Text('割り込み'),
                    showCheckmark: false,
                    selected: interrupt,
                    visualDensity: VisualDensity.compact,
                    onSelected: busy ? null : onInterrupt,
                  ),
                  const SizedBox(width: 10),
                  for (final m in AiMode.offered)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        key: ValueKey('ai-mode-${m.name}'),
                        label: Text(m.label),
                        avatar: status?.canUse(m) == false
                            ? const Icon(Icons.lock_outline_rounded, size: 14)
                            : null,
                        selected: config.mode == m,
                        visualDensity: VisualDensity.compact,
                        tooltip: m.help,
                        onSelected: (_) async {
                          if (status?.canUse(m) == false) {
                            showMessage(context, '「${m.label}」は上のプランで使えます');
                            await openPaywall(context);
                            return;
                          }
                          await saveAiConfig(ref, {'mode': m.name});
                          if (context.mounted) showMessage(context, m.help);
                        },
                      ),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 6, 8),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      key: const ValueKey('ai-input'),
                      controller: controller,
                      minLines: 1,
                      maxLines: 4,
                      maxLength: 1000,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => onSend(),
                      decoration: InputDecoration(
                        hintText: interrupt ? '割り込ませる予定（例：電話対応30分）' : 'AIに頼む',
                        counterText: '',
                        isDense: true,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(20),
                        ),
                      ),
                    ),
                  ),
                  IconButton(
                    key: const ValueKey('ai-send'),
                    tooltip: '送る',
                    onPressed: busy ? null : onSend,
                    icon: Icon(Icons.send_rounded, color: neo.primary),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
