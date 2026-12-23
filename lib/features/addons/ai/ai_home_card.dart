import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/settings.dart';
import '../../../core/theme.dart';
import '../../../core/time_utils.dart';
import '../../../core/undo.dart';
import '../../../data/models.dart';
import '../../../data/providers.dart';
import 'ai_chat_screen.dart';
import 'ai_models.dart';
import 'ai_paywall.dart';
import 'ai_providers.dart';
import 'ai_service.dart';
import 'ai_suggest.dart';

final _briefProvider = StreamProvider.autoDispose
    .family<AiBrief?, (String, AiTone)>(
      (ref, key) => ref.watch(aiStoreProvider).watchBrief(key.$1, key.$2),
    );

/// ストイックの「時間帯のひと言」。時間帯ごとに1回だけ AI で作り、この端末に保存する。
final _quoteProvider = FutureProvider.autoDispose.family<String?, String>((
  ref,
  key,
) async {
  final prefs = ref.read(sharedPreferencesProvider);
  final saved = prefs?.getString('ai_quote_$key');
  if (saved != null) return saved;
  final recent = prefs?.getStringList('ai_quote_recent') ?? const <String>[];
  try {
    final quote = await ref
        .read(aiServiceProvider)
        .quote(slot: key.split('_').last, recent: recent);
    if (quote.isEmpty) return null;
    await prefs?.setString('ai_quote_$key', quote);
    await prefs?.setStringList('ai_quote_recent', [quote, ...recent.take(4)]);
    return quote;
  } on AiException {
    return null;
  }
});

/// ホームの「AIのおすすめ」：予定から作るおすすめ（AI を使わない）と、「AIで更新」で AI が作るおすすめ。
/// ストイックの口調では、時間帯のひと言も出す。有料プランで、データの送信に同意しているときだけ出す。
class AiHomeCard extends ConsumerStatefulWidget {
  const AiHomeCard({
    super.key,
    required this.day,
    required this.blocks,
    required this.now,
  });

  final DateTime day;
  final List<Block> blocks;
  final DateTime now;

  @override
  ConsumerState<AiHomeCard> createState() => _AiHomeCardState();
}

class _AiHomeCardState extends ConsumerState<AiHomeCard> {
  bool _open = false;
  bool _busy = false;

  Future<void> _refresh() async {
    if (!await ensureAiConsent(context, ref) || !mounted) return;
    setState(() => _busy = true);
    try {
      final tone = ref.read(aiConfigProvider).tone;
      final brief = await ref
          .read(aiServiceProvider)
          .brief(day: widget.day, tone: tone);
      if (!mounted) return;
      ref.read(aiStatusNotifierProvider).setBriefsLeft(brief.briefsLeft);
      ref.read(aiStatusNotifierProvider).recheck();
      setState(() => _open = true);
    } on AiException catch (e) {
      if (!mounted) return;
      showMessage(context, e.message);
      if (e.needsPlan) {
        ref.read(aiStatusNotifierProvider).recheck();
        await openPaywall(context);
      }
    } catch (e) {
      debugPrint('AIのおすすめを作れませんでした: $e');
      if (mounted) showMessage(context, 'うまくいきませんでした。もう一度お試しください');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final neo = context.neo;
    final status = ref.watch(aiStatusProvider).value;
    final config = ref.watch(aiConfigProvider);
    if (status == null || !status.plan.hasAi || !config.consent) {
      return const SizedBox.shrink();
    }
    if (dateOnly(widget.day).isBefore(dateOnly(widget.now))) {
      return const SizedBox.shrink();
    }
    final date = dateKey(widget.day);
    final brief = ref.watch(_briefProvider((date, config.tone))).value;
    final inbox = ref.watch(inboxProvider);
    final items =
        brief?.items ??
        ruleSuggestions(
          day: widget.day,
          now: widget.now,
          blocks: widget.blocks,
          inboxCount: inbox.length,
          tone: config.tone,
        );
    final quote = config.tone == AiTone.stoic && config.quote
        ? ref
              .watch(
                _quoteProvider(
                  '${dateKey(widget.now)}_${timeSlotOf(widget.now)}',
                ),
              )
              .value
        : null;
    final shown = _open ? items : items.take(1).toList();
    final noMoreBriefs = status.briefsLeft == 0;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
      child: Material(
        color: neo.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: neo.line),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 4, 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (quote != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6, right: 8),
                  child: Text(
                    quote,
                    key: const ValueKey('ai-quote'),
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: neo.ink,
                    ),
                  ),
                ),
              Row(
                children: [
                  Icon(
                    Icons.auto_awesome_rounded,
                    size: 16,
                    color: neo.primary,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    brief == null ? 'おすすめ' : 'AIのおすすめ・${hm(brief.at)}',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: neo.ink,
                    ),
                  ),
                  const Spacer(),
                  TextButton(
                    key: const ValueKey('ai-brief-refresh'),
                    onPressed: _busy || noMoreBriefs ? null : _refresh,
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                    ),
                    child: _busy
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Text(noMoreBriefs ? '明日また更新できます' : 'AIで更新'),
                  ),
                  if (items.length > 1)
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: _open ? '閉じる' : 'すべて見る',
                      icon: Icon(
                        _open
                            ? Icons.expand_less_rounded
                            : Icons.expand_more_rounded,
                        color: neo.subtle,
                      ),
                      onPressed: () => setState(() => _open = !_open),
                    ),
                ],
              ),
              for (final s in shown)
                InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => openAiChat(context, initialText: s.prompt),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(0, 4, 8, 4),
                    child: Row(
                      children: [
                        Icon(s.iconData, size: 16, color: neo.subtle),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            s.text,
                            maxLines: _open ? 3 : 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 12.5, color: neo.ink),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              if (items.isEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(0, 2, 8, 4),
                  child: Text(
                    'AIに話しかけて、予定を組み立てましょう',
                    style: TextStyle(fontSize: 12.5, color: neo.subtle),
                  ),
                ),
              // 「AIで更新」で使った AI の割合（ここで「今日のAI 残り◯%」が減ったと分かるように）
              if (briefCostLabel(brief) case final cost?)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    cost,
                    key: const ValueKey('ai-brief-cost'),
                    style: TextStyle(fontSize: 11, color: neo.subtle),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// AI のおすすめを作るのに使った AI の割合（チャットの返事の下と同じ書き方）。分からなければ null
String? briefCostLabel(AiBrief? brief) =>
    brief == null || brief.costPercent <= 0
    ? null
    : '今日のAIの${formatAiPercent(brief.costPercent)}%';
