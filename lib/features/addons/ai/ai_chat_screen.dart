import 'dart:math' as math;

import 'package:flutter/services.dart';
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
import 'ai_store.dart';

Future<void> openAiChat(BuildContext context, {String? initialText}) =>
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => AiChatScreen(initialText: initialText),
      ),
    );

/// チャットの1件。
class _Entry {
  _Entry.user(this.text, {this.id})
    : role = 'user',
      saved = text,
      items = const [],
      meta = null;

  /// 「操作の記録」。[content] は保存した文（画面には AI 向けの注意書きを省いて出す）。
  _Entry.note(String content, {this.id})
    : role = 'note',
      text = activityText(content),
      saved = content,
      items = const [],
      meta = null;
  _Entry.assistant(
    this.text, {
    this.id,
    this.items = const [],
    this.inverse,
    this.meta,
  }) : role = 'assistant',
       saved = text;
  _Entry.error(this.text)
    : role = 'error',
      saved = null,
      items = const [],
      meta = null;

  /// 保存先での番号。送ったばかりで、まだ分からないときは null。
  String? id;

  /// 保存されている文（エラーの表示など、保存しないものは null）。
  final String? saved;

  /// 送れなかった発言（ふつうは保存されていない）。
  bool failed = false;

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

  /// アプリで処理した返事の、もとの依頼（［AIでやり直す］に使う。前回までの履歴には無い）。
  _Request? request;

  /// コピーする文：太字の記号を除き、変えた予定も付ける。
  String get copyText => [
    role == 'assistant' ? text.replaceAllMapped(_bold, (m) => m[1]!) : text,
    for (final i in items) i.line,
  ].join('\n');
}

/// 送った依頼と、その発言。
class _Request {
  const _Request(this.message, {required this.interrupt, required this.sent});
  final String message;
  final bool interrupt;
  final _Entry sent;
}

/// AI の返事に入ることがある太字の記号（**太字**）。
final _bold = RegExp(r'\*\*(.+?)\*\*');

/// 太字の記号を、実際の太字にする。
TextSpan _boldSpan(String text) {
  final spans = <TextSpan>[];
  var at = 0;
  for (final m in _bold.allMatches(text)) {
    if (m.start > at) spans.add(TextSpan(text: text.substring(at, m.start)));
    spans.add(
      TextSpan(
        text: m[1],
        style: const TextStyle(fontWeight: FontWeight.w700),
      ),
    );
    at = m.end;
  }
  if (at < text.length) spans.add(TextSpan(text: text.substring(at)));
  return TextSpan(children: spans);
}

extension on AiChangeItem {
  /// 「追加　12/22（火） 15:00〜17:30　勉強」
  String get line =>
      '$kindLabel　${formatDayShortWithWeekday(start)} ${formatRange(start, end)}　$title';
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
            _Entry.note(m.content, id: m.id)
          else if (m.role == 'user')
            _Entry.user(m.content, id: m.id)
          else
            _Entry.assistant(m.content, id: m.id),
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

  /// 送って、うまくいったかを返す。[redo] なら、その依頼を必ず AI に任せる（［AIでやり直す］）。
  Future<bool> _send([String? text, _Request? redo]) async {
    final message = redo?.message ?? (text ?? _input.text).trim();
    if (message.isEmpty || _busy) return false;
    final config = ref.read(aiConfigProvider);
    final status = ref.read(aiStatusProvider).value;
    final interrupt = redo?.interrupt ?? _interrupt;
    // 返事を待つあいだに画面を閉じても、AI が作った変更はカレンダーに入れる
    // （閉じたあとは ref を使えないので、先に取っておく）
    final service = ref.read(aiServiceProvider);
    final actions = ref.read(calendarActionsProvider);
    final notifier = ref.read(aiStatusNotifierProvider);
    final sent = _Entry.user(interrupt ? '⚡割り込み：$message' : message);
    setState(() {
      _busy = true;
      _entries.add(sent);
      if (text == null && redo == null) _input.clear();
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
        forceAi: redo != null,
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
        return true;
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
            }
            ..request = result.local
                ? _Request(message, interrupt: interrupt, sent: sent)
                : null,
        );
        if (redo == null) _interrupt = false;
      });
      return true;
    } on AiException catch (e) {
      sent.failed = true;
      if (!mounted) return false;
      setState(() => _entries.add(_Entry.error(e.message)));
      // サーバーが「プランなし」と言ったら、アプリが覚えているプランも読み直す
      if (e.needsPlan || e.reason == 'budget') {
        ref.read(aiStatusNotifierProvider).recheck();
      }
      if (e.needsPlan && redo == null) await openPaywall(context);
      return false;
    } catch (e) {
      debugPrint('AIの返事を反映できませんでした: $e');
      if (!mounted) return false;
      setState(() => _entries.add(_Entry.error('うまくいきませんでした。もう一度お試しください')));
      return false;
    } finally {
      if (mounted) {
        setState(() => _busy = false);
        _scrollToEnd();
      }
    }
  }

  /// アプリで処理した結果を取り消して、同じ依頼を AI に任せる。
  /// AI に任せられなかったら（通信・残りの不足など）、アプリで処理した結果に戻す。
  Future<void> _redoWithAi(_Entry entry) async {
    final request = entry.request;
    if (request == null || entry.undone || _busy) return;
    final store = ref.read(aiStoreProvider);
    final actions = ref.read(calendarActionsProvider);
    final restores = <Future<void> Function()>[];
    ChangeSet? again;
    Future<void> putBack() async {
      try {
        if (again != null) await actions.apply(again);
        // 消したのと逆の順に戻す
        for (final restore in restores.reversed) {
          await restore();
        }
      } catch (e) {
        debugPrint('アプリで処理した結果に戻せませんでした: $e');
        showGlobalMessage(saveFailedMessage);
      }
    }

    setState(() => _busy = true);
    try {
      // 前のやり取りは履歴からも消す（AI が「もう入れた」と思わないように）
      await _linkIds(store);
      for (final e in [request.sent, entry]) {
        if (e.id case final id?) restores.add(await store.deleteMessage(id));
      }
      if (entry.inverse case final inverse?) {
        again = await actions.apply(inverse);
      }
    } catch (e) {
      debugPrint('AIでやり直せませんでした: $e');
      await putBack();
      if (!mounted) return;
      setState(() => _busy = false);
      showMessage(context, 'やり直せませんでした。通信を確かめて、もう一度お試しください');
      return;
    }
    if (!mounted) return putBack();
    final old = [
      for (final e in _entries)
        if (e == request.sent || e == entry) e,
    ];
    final at = _entries.indexOf(old.first);
    setState(() {
      _entries.removeWhere(old.contains);
      _busy = false;
    });
    final before = {..._entries};
    if (await _send(null, request)) return;
    await putBack();
    if (!mounted) return;
    setState(() {
      // 送り直した発言は消し、もとの発言と結果に戻す（エラーの表示は残す）
      _entries.removeWhere((e) => e.role == 'user' && !before.contains(e));
      _entries.insertAll(at.clamp(0, _entries.length), old);
    });
    _scrollToEnd();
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
      _entries.add(_Entry.note(note));
    });
    _scrollToEnd();
  }

  /// 送ったばかりの発言に、保存先の番号を結びつける（番号はサーバーが付けるので、画面には無い）。
  /// 新しいほうから順に、まだ結びついていない同じ文を探す。
  Future<void> _linkIds(AiStore store) async {
    final saved = (await store.recentMessages(
      limit: math.max(50, _entries.length + 10),
    )).reversed.toList();
    final used = {for (final e in _entries) ?e.id};
    // 送れなかった発言は後回しにする（同じ文を送り直したとき、送れたほうと取り違えないように）
    final newestFirst = _entries.reversed.toList();
    for (final e in [
      ...newestFirst.where((e) => !e.failed),
      ...newestFirst.where((e) => e.failed),
    ]) {
      if (e.id != null || e.saved == null) continue;
      final role = e.role == 'assistant' ? 'assistant' : 'user';
      final m = saved
          .where(
            (m) =>
                !used.contains(m.id) && m.role == role && m.content == e.saved,
          )
          .firstOrNull;
      if (m == null) continue;
      e.id = m.id;
      used.add(m.id);
    }
  }

  Future<void> _copy(_Entry entry) async {
    try {
      await Clipboard.setData(ClipboardData(text: entry.copyText));
      if (mounted) showMessage(context, 'コピーしました');
    } catch (e) {
      debugPrint('コピーできませんでした: $e');
      if (mounted) showMessage(context, 'コピーできませんでした');
    }
  }

  /// チャットから1件消す。カレンダーの予定は変えない。
  Future<void> _delete(_Entry entry) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final store = ref.read(aiStoreProvider);
    Future<void> Function()? restore;
    try {
      if (entry.id == null && entry.saved != null) await _linkIds(store);
      if (entry.id case final id?) restore = await store.deleteMessage(id);
    } catch (e) {
      debugPrint('チャットを削除できませんでした: $e');
      if (mounted) showMessage(context, '削除できませんでした。通信を確かめて、もう一度お試しください');
      return;
    }
    final index = _entries.indexOf(entry);
    if (index < 0) return;
    if (mounted) setState(() => _entries.removeAt(index));
    messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: const Text('チャットから削除しました（予定は変わりません）'),
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 5),
          persist: false,
          action: SnackBarAction(
            label: '元に戻す',
            onPressed: () async {
              try {
                await restore?.call();
              } catch (e) {
                debugPrint('チャットを元に戻せませんでした: $e');
                showGlobalMessage(saveFailedMessage);
                return;
              }
              if (!mounted) return;
              setState(
                () => _entries.insert(index.clamp(0, _entries.length), entry),
              );
            },
          ),
        ),
      );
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
          ? _Locked(
              plan: plan,
              unknown: status.hasError && !status.hasValue,
              onRetry: () => ref.read(aiStatusNotifierProvider).recheck(),
            )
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
                                  key: ObjectKey(_entries[i]),
                                  entry: _entries[i],
                                  menuKey: ValueKey('ai-menu-$i'),
                                  onCopy: () => _copy(_entries[i]),
                                  // 返事を待っている発言は、まだ保存されていないので消せない
                                  onDelete: _busy && _entries[i].id == null
                                      ? null
                                      : () => _delete(_entries[i]),
                                  onUndo: () => _undo(_entries[i]),
                                  // やり直せるのは、いちばん新しい返事だけ（後ろのエラーの表示は数えない）
                                  onRedo:
                                      !_busy &&
                                          _entries
                                              .skip(i + 1)
                                              .every(
                                                (e) => e.role == 'error',
                                              ) &&
                                          _entries[i].request != null &&
                                          !_entries[i].undone
                                      ? () => _redoWithAi(_entries[i])
                                      : null,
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
  const _Locked({
    required this.plan,
    required this.unknown,
    required this.onRetry,
  });
  final AiPlan plan;

  /// プランを確認できなかった（未加入とは限らない）。
  final bool unknown;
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
          unknown
              ? 'プランを確認できませんでした'
              : plan.isPaid
              ? 'AIアシスタントはライト以上で使えます'
              : 'AIアシスタントは有料プランで使えます',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w700,
            color: neo.ink,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          unknown
              ? planUnknownMessage
              : '「明日 資料作成2時間」「今日の残りを組み直して」のように'
                    '話しかけるだけで、AIが予定を組み立てます。ずらせない予定は動かしません。',
          textAlign: TextAlign.center,
          style: TextStyle(color: neo.subtle, height: 1.6, fontSize: 13),
        ),
        const SizedBox(height: 20),
        if (!unknown)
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
    super.key,
    required this.entry,
    required this.menuKey,
    required this.onCopy,
    required this.onDelete,
    required this.onUndo,
    required this.onRedo,
    required this.onToggleKind,
  });
  final _Entry entry;
  final Key menuKey;
  final VoidCallback onCopy;

  /// null なら、今は消せない。
  final VoidCallback? onDelete;
  final VoidCallback onUndo;

  /// ［AIでやり直す］。null なら出さない。
  final VoidCallback? onRedo;
  final ValueChanged<int> onToggleKind;

  List<PopupMenuEntry<VoidCallback>> _menuItems(BuildContext context) => [
    PopupMenuItem(
      value: onCopy,
      child: const Row(
        children: [
          Icon(Icons.copy_rounded, size: 18),
          SizedBox(width: 10),
          Text('コピー'),
        ],
      ),
    ),
    PopupMenuItem(
      value: onDelete,
      enabled: onDelete != null,
      child: const Row(
        children: [
          Icon(Icons.delete_outline_rounded, size: 18),
          SizedBox(width: 10),
          Text('チャットから削除'),
        ],
      ),
    ),
  ];

  /// 長押しでも、同じメニューをその場所に出す。
  Future<void> _openMenu(BuildContext context, Offset at) async {
    final overlay =
        Overlay.of(context).context.findRenderObject()! as RenderBox;
    final action = await showMenu<VoidCallback>(
      context: context,
      position: RelativeRect.fromRect(
        at & Size.zero,
        Offset.zero & overlay.size,
      ),
      items: _menuItems(context),
    );
    action?.call();
  }

  Widget _withMenu(BuildContext context, Widget child, {bool before = false}) {
    final menu = SizedBox(
      width: 32,
      height: 40,
      child: PopupMenuButton<VoidCallback>(
        key: menuKey,
        tooltip: 'コピー・削除',
        padding: EdgeInsets.zero,
        iconSize: 18,
        icon: Icon(Icons.more_vert_rounded, color: context.neo.subtle),
        onSelected: (action) => action(),
        itemBuilder: _menuItems,
      ),
    );
    final body = Flexible(
      child: GestureDetector(
        onLongPressStart: (d) => _openMenu(context, d.globalPosition),
        child: child,
      ),
    );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: before ? [menu, body] : [body, menu],
    );
  }

  @override
  Widget build(BuildContext context) {
    final neo = context.neo;
    if (entry.role == 'note') {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Center(
          child: _withMenu(
            context,
            Text(
              entry.text,
              textAlign: TextAlign.center,
              style: TextStyle(color: neo.subtle, fontSize: 11.5),
            ),
          ),
        ),
      );
    }
    final mine = entry.role == 'user';
    final error = entry.role == 'error';
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: _withMenu(
        context,
        before: mine,
        ConstrainedBox(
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
                Text.rich(
                  mine || error
                      ? TextSpan(text: entry.text)
                      : _boldSpan(entry.text),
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
                if (onRedo != null)
                  TextButton.icon(
                    key: const ValueKey('ai-redo'),
                    onPressed: onRedo,
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                    ),
                    icon: const Icon(Icons.auto_awesome_rounded, size: 15),
                    label: const Text('AIでやり直す'),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ResultCard extends StatefulWidget {
  const _ResultCard({
    required this.entry,
    required this.onUndo,
    required this.onToggleKind,
  });
  final _Entry entry;
  final VoidCallback onUndo;
  final ValueChanged<int> onToggleKind;

  @override
  State<_ResultCard> createState() => _ResultCardState();
}

class _ResultCardState extends State<_ResultCard> {
  /// これより多いときは、初めの数件だけ出して畳む（毎日の予定をまとめて入れたとき）。
  static const _maxRows = 7;
  static const _foldedRows = 5;
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final neo = context.neo;
    final entry = widget.entry;
    final foldable = entry.items.length > _maxRows;
    final shown = foldable && !_open ? _foldedRows : entry.items.length;
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 6, 4, 4),
      decoration: BoxDecoration(
        color: neo.primarySoft,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final (n, i) in entry.items.take(shown).indexed)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      i.line,
                      maxLines: 2,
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
                        onTap: () => widget.onToggleKind(n),
                      ),
                    ),
                ],
              ),
            ),
          if (foldable)
            TextButton(
              key: const ValueKey('ai-items-more'),
              onPressed: () => setState(() => _open = !_open),
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 4),
              ),
              child: Text(
                _open ? '畳む' : 'ほか${entry.items.length - _foldedRows}件を表示',
              ),
            ),
          if (entry.inverse != null)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: entry.undone ? null : widget.onUndo,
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
