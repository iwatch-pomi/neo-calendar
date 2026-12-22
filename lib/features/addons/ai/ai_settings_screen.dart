import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/env.dart';
import '../../../core/open_url.dart';
import '../../../core/theme.dart';
import '../../../core/undo.dart';
import '../../../core/widgets.dart';
import 'ai_models.dart';
import 'ai_paywall.dart';
import 'ai_providers.dart';
import 'ai_training_note.dart';

/// AIアシスタントの設定：プラン・口調・カスタム指示・クイックボタン・データの送信。
class AiSettingsScreen extends ConsumerStatefulWidget {
  const AiSettingsScreen({super.key});

  @override
  ConsumerState<AiSettingsScreen> createState() => _AiSettingsScreenState();
}

class _AiSettingsScreenState extends ConsumerState<AiSettingsScreen> {
  late final TextEditingController _instructions;
  final _newQuick = TextEditingController();

  @override
  void initState() {
    super.initState();
    _instructions = TextEditingController(
      text: ref.read(aiConfigProvider).instructions,
    );
  }

  @override
  void dispose() {
    _instructions.dispose();
    _newQuick.dispose();
    super.dispose();
  }

  Future<void> _save(Map<String, Object?> values, [String? done]) async {
    await saveAiConfig(ref, values);
    if (mounted && done != null) showMessage(context, done);
  }

  @override
  Widget build(BuildContext context) {
    final neo = context.neo;
    final config = ref.watch(aiConfigProvider);
    final status = ref.watch(aiStatusProvider).value;
    final plan = status?.plan ?? AiPlan.none;

    return Scaffold(
      appBar: AppBar(title: const Text('AIアシスタントの設定')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
        children: [
          const SectionLabel('プラン'),
          NeoCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  plan.isPaid ? '${plan.label}プラン' : '未加入',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 16,
                    color: neo.ink,
                  ),
                ),
                if (plan == AiPlan.mini) ...[
                  const SizedBox(height: 2),
                  Text(
                    'Googleカレンダー連携だけのプランです。AIはライト以上で使えます',
                    style: TextStyle(color: neo.subtle, fontSize: 12.5),
                  ),
                ],
                if (status != null && plan.hasAi) ...[
                  const SizedBox(height: 2),
                  Text(
                    '${status.usage.label}'
                    '${status.briefsLeft == null ? '' : '・AIで更新 あと${status.briefsLeft}回'}',
                    style: TextStyle(color: neo.subtle, fontSize: 12.5),
                  ),
                ],
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  children: [
                    FilledButton.tonal(
                      onPressed: () => openPaywall(context),
                      child: Text(plan.isPaid ? 'プランを変える' : 'プランを見る'),
                    ),
                    if (plan.isPaid)
                      TextButton(
                        onPressed: () =>
                            openUrl(context, Env.manageSubscriptionsUrl),
                        child: const Text('解約・お支払いの管理'),
                      ),
                  ],
                ),
              ],
            ),
          ),
          const SectionLabel('返事の口調'),
          NeoCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                PillSelector<AiTone>(
                  options: [for (final t in AiTone.values) (t, t.label)],
                  selected: config.tone,
                  onSelected: (t) => _save({'tone': t.name}),
                ),
                const SizedBox(height: 8),
                Text(
                  config.tone == AiTone.stoic
                      ? 'コーチのように、短く言い切る口調で返します（敬語なし）。'
                      : 'ていねいで前向きな口調で返します。',
                  style: TextStyle(color: neo.subtle, fontSize: 12.5),
                ),
                if (config.tone == AiTone.stoic)
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('ホームに時間帯のひと言を出す'),
                    subtitle: const Text('朝・昼・夕方・夜に1回ずつ、AIが短いひと言を作ります'),
                    value: config.quote,
                    onChanged: (v) => _save({'quote': v}),
                  ),
              ],
            ),
          ),
          const SectionLabel('AIが追加する予定'),
          NeoCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                PillSelector<bool>(
                  key: const ValueKey('ai-new-block-kind'),
                  options: const [(false, 'ずらせる予定'), (true, 'ずらせない予定')],
                  selected: config.newBlockFixed,
                  onSelected: (v) =>
                      _save({'newBlockKind': v ? 'fixed' : 'flex'}),
                ),
                const SizedBox(height: 8),
                Text(
                  config.newBlockFixed
                      ? '会議や授業のように、時間の決まった予定として追加します。遅れてもずれません。'
                      : '作業などのずらせる予定として追加します。遅れたときに、後ろへずらせます。',
                  style: TextStyle(color: neo.subtle, fontSize: 12.5),
                ),
                const SizedBox(height: 4),
                Text(
                  '追加したあとでも、チャットの結果から1件ずつ切り替えられます。',
                  style: TextStyle(color: neo.subtle, fontSize: 12.5),
                ),
              ],
            ),
          ),
          const SectionLabel('割り込みの決まり'),
          NeoCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '始める時刻',
                  style: TextStyle(color: neo.subtle, fontSize: 12.5),
                ),
                const SizedBox(height: 6),
                PillSelector<String>(
                  options: const [('now', '今すぐ'), ('after_current', '今の予定のあと')],
                  selected: config.interrupt.start,
                  onSelected: (v) => _save({'interruptStart': v}),
                ),
                const SizedBox(height: 10),
                Text(
                  '後ろのずらせる予定',
                  style: TextStyle(color: neo.subtle, fontSize: 12.5),
                ),
                const SizedBox(height: 6),
                PillSelector<String>(
                  options: const [('slide', '後ろへずらす'), ('trim', '重なりを削る')],
                  selected: config.interrupt.mode,
                  onSelected: (v) => _save({'interruptMode': v}),
                ),
              ],
            ),
          ),
          const SectionLabel('AIへのカスタム指示'),
          NeoCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                TextField(
                  key: const ValueKey('ai-instructions'),
                  controller: _instructions,
                  minLines: 3,
                  maxLines: 8,
                  maxLength: maxInstructionsLength,
                  decoration: const InputDecoration(
                    hintText: '例：午前は集中する作業、午後は打ち合わせや軽い作業にして。昼休みは12:00〜13:00。',
                    border: OutlineInputBorder(),
                  ),
                ),
                TextButton(
                  onPressed: () => _save({
                    'instructions': _instructions.text.trim(),
                  }, 'カスタム指示を保存しました'),
                  child: const Text('保存'),
                ),
              ],
            ),
          ),
          Text(
            '毎回AIに渡されるので、短く書くとAIの使用量を節約できます。',
            style: TextStyle(color: neo.subtle, fontSize: 12),
          ),
          SectionLabel('クイックボタン', count: config.quickActions.length),
          NeoCard(
            padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
            child: Column(
              children: [
                for (final q in config.quickActions)
                  Row(
                    children: [
                      Expanded(
                        child: Text(q, style: TextStyle(color: neo.ink)),
                      ),
                      IconButton(
                        tooltip: '削除',
                        icon: Icon(
                          Icons.remove_circle_outline_rounded,
                          color: neo.subtle,
                        ),
                        onPressed: () => _save({
                          'quickActions': [
                            for (final x in config.quickActions)
                              if (x != q) x,
                          ],
                        }),
                      ),
                    ],
                  ),
                if (config.quickActions.length < maxQuickActions)
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _newQuick,
                          maxLength: maxQuickActionLength,
                          decoration: const InputDecoration(
                            hintText: '例：明日の午前を組んで',
                            counterText: '',
                            isDense: true,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: '追加',
                        icon: Icon(
                          Icons.add_circle_outline_rounded,
                          color: neo.primary,
                        ),
                        onPressed: () {
                          final list = normalizeQuickActions([
                            ...config.quickActions,
                            _newQuick.text,
                          ]);
                          _newQuick.clear();
                          _save({'quickActions': list});
                        },
                      ),
                    ],
                  ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    onPressed: () =>
                        _save({'quickActions': defaultQuickActions}),
                    child: const Text('はじめの状態に戻す'),
                  ),
                ),
              ],
            ),
          ),
          const SectionLabel('データの送信'),
          NeoCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const AiTrainingNote(),
                const SizedBox(height: 12),
                Text(
                  'AIを使うときは、依頼の文・直近の会話・予定とToDoのタイトルと日時・カスタム指示を、'
                  '返事を作るために Anthropic（米国）へ送ります。',
                  style: TextStyle(
                    color: neo.subtle,
                    fontSize: 12.5,
                    height: 1.6,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  'Googleカレンダーの予定',
                  style: TextStyle(
                    color: neo.ink,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  googleEventsAiNote,
                  key: const ValueKey('ai-google-note'),
                  style: TextStyle(
                    color: neo.subtle,
                    fontSize: 12.5,
                    height: 1.6,
                  ),
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        config.consent ? '同意済み' : '未同意（AIは使えません）',
                        style: TextStyle(
                          color: neo.ink,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: () async {
                        if (config.consent) {
                          await _save({
                            'consent': false,
                          }, '同意を取り消しました。AIは使われません');
                        } else if (context.mounted) {
                          await ensureAiConsent(context, ref);
                        }
                      },
                      child: Text(config.consent ? '取り消す' : '同意する'),
                    ),
                  ],
                ),
                TextButton(
                  onPressed: () => openUrl(context, Env.privacyPolicyUrl),
                  child: const Text('プライバシーポリシー'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
