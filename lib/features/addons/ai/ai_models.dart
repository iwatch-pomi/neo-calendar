import 'package:material_ui/material_ui.dart';

import '../../../data/change_set.dart';
import '../../../data/models.dart';

/// AIアシスタント（有料アドオン）のアドオン ID。AI が作った予定の addonId にも入る。
const aiAddonId = 'ai_assistant';

/// 有料プラン。AIアシスタントと Googleカレンダー連携は有料プランだけが使える。
/// ミニは Googleカレンダー連携だけ（AI なし）。ライトは両方使える。
/// 上のプラン（プロ）を戻すときは、ここと functions/src/plans.ts に足す（plans.ts の説明を参照）。
/// 値段・上限はサーバー（functions/src/plans.ts）が決める。ここは画面に出す説明だけ。
enum AiPlan {
  none('未加入', 0, '', []),
  mini('ミニ', 150, 'Googleカレンダー連携だけ', ['Googleカレンダー連携', 'AIアシスタントは使えません']),
  plus('ライト', 480, 'Googleカレンダー連携＋AIアシスタント', [
    'Googleカレンダー連携',
    'AIチャット 1日5回・月60回ほど',
    'AIで更新（今日のおすすめ）は回数の制限なし',
    'カスタム指示・ストイックのひと言',
  ]);

  const AiPlan(this.label, this.priceYen, this.tagline, this.features);

  final String label;

  /// 月の料金の目安（円）。実際の値段は App Store の表示を使う。
  final int priceYen;
  final String tagline;
  final List<String> features;

  bool get isPaid => this != AiPlan.none;

  /// AIアシスタントを使えるか（ライト以上）。
  bool get hasAi => isPaid && this != AiPlan.mini;

  /// Googleカレンダー連携を使えるか（すべての有料プラン）。
  bool get hasGoogleCalendar => isPaid;

  static AiPlan parse(Object? v) =>
      AiPlan.values.where((p) => p.name == v).firstOrNull ?? AiPlan.none;

  /// 安い順。
  static const paid = [AiPlan.mini, AiPlan.plus];

  /// 申し込み画面で最初に選んでおく・「おすすめ」を付けるプラン。
  static const recommended = AiPlan.plus;
}

/// AI の使い方。
enum AiMode {
  save('節約', 'アプリで処理できる依頼は AI を使いません'),
  normal('通常', 'すべての依頼を AI（Haiku）が考えます'),
  boost('強化', 'すべての依頼を Sonnet が丁寧に考えます'),
  max('最大', 'いちばん賢い AI（Opus）。振り返りや分析に');

  const AiMode(this.label, this.help);
  final String label;
  final String help;

  static AiMode parse(Object? v) =>
      AiMode.values.where((m) => m.name == v).firstOrNull ?? AiMode.save;

  /// 画面に出すモード。最大モードを使えるプランは今は無いので出さない（プロを戻したら max を足す）。
  static const offered = [AiMode.save, AiMode.normal, AiMode.boost];
}

/// 返事の口調。
enum AiTone {
  soft('やさしい'),
  stoic('ストイック');

  const AiTone(this.label);
  final String label;

  static AiTone parse(Object? v) => v == 'stoic' ? AiTone.stoic : AiTone.soft;
}

/// AI の残り（今日と今月の少ないほう）。
@immutable
class AiUsage {
  const AiUsage({
    required this.remainingPercent,
    this.exhausted = false,
    this.reason,
  });

  final int remainingPercent;
  final bool exhausted;

  /// 'day'（今日の分を使い切った）／'month'（今月の分を使い切った）
  final String? reason;

  static const full = AiUsage(remainingPercent: 100);

  factory AiUsage.fromJson(Object? json) {
    final m = _map(json);
    return AiUsage(
      remainingPercent: (m['remainingPercent'] as num?)?.toInt() ?? 0,
      exhausted: m['exhausted'] == true,
      reason: m['reason'] as String?,
    );
  }

  String get label => exhausted
      ? (reason == 'month' ? '今月の上限に達しました' : '今日の上限に達しました')
      : '今日のAI 残り$remainingPercent%';
}

/// 契約した場所。
enum PlanStore {
  appStore('app_store'),
  playStore('play_store'),

  /// Web 版（Stripe）。
  web('stripe');

  const PlanStore(this.id);

  /// サーバーでの名前（functions/src/subscriptions.ts の BillingStore）。
  final String id;
}

/// 続いている契約の1つ。どこで契約していても、すべての端末に同じものが届く。
@immutable
class PlanSubscription {
  const PlanSubscription({
    required this.store,
    required this.plan,
    this.expiresAt,
    this.willRenew = true,
    this.billingIssue = false,
  });

  final PlanStore store;
  final AiPlan plan;

  /// この契約で使える期限。
  final DateTime? expiresAt;

  /// 次も自動で更新されるか（解約の手続きをしたら false）。
  final bool willRenew;

  /// 更新の支払いに失敗していて、引き落としをやり直している。
  final bool billingIssue;

  static PlanSubscription? fromJson(Object? json) {
    final m = _map(json);
    final store = PlanStore.values.where((s) => s.id == m['store']).firstOrNull;
    if (store == null) return null;
    return PlanSubscription(
      store: store,
      plan: AiPlan.parse(m['plan']),
      expiresAt: DateTime.tryParse(m['expiresAt'] as String? ?? '')?.toLocal(),
      willRenew: m['willRenew'] != false,
      billingIssue: m['billingIssue'] == true,
    );
  }
}

/// プランと残り。
@immutable
class AiStatus {
  const AiStatus({
    required this.plan,
    required this.usage,
    this.briefsLeft,
    this.modes = const [],
    this.subscriptions = const [],
    this.webPurchase = false,
  });

  final AiPlan plan;
  final AiUsage usage;

  /// 今日あと何回「AIで更新」を使えるか。null は上限なし。
  final int? briefsLeft;
  final List<AiMode> modes;

  /// 続いている契約。二重課金を防ぐため、ほかの場所の契約があれば購入を止める。
  final List<PlanSubscription> subscriptions;

  /// Web 版で申し込めるか（サーバーが決める）。
  final bool webPurchase;

  static const none = AiStatus(plan: AiPlan.none, usage: AiUsage.full);

  factory AiStatus.fromJson(Object? json) {
    final m = _map(json);
    return AiStatus(
      plan: AiPlan.parse(m['plan']),
      usage: AiUsage.fromJson(m['usage']),
      briefsLeft: (m['briefsLeft'] as num?)?.toInt(),
      modes: [
        for (final v in (m['modes'] as List?) ?? const []) AiMode.parse(v),
      ],
      subscriptions: [
        for (final v in (m['subscriptions'] as List?) ?? const [])
          ?PlanSubscription.fromJson(v),
      ],
      webPurchase: m['webPurchase'] == true,
    );
  }

  bool canUse(AiMode mode) => modes.contains(mode);

  AiStatus copyWith({AiUsage? usage, int? briefsLeft}) => AiStatus(
    plan: plan,
    usage: usage ?? this.usage,
    briefsLeft: briefsLeft ?? this.briefsLeft,
    modes: modes,
    subscriptions: subscriptions,
    webPurchase: webPurchase,
  );
}

/// 結果カードの1件。
@immutable
class AiChangeItem {
  const AiChangeItem({
    required this.kind,
    required this.title,
    required this.start,
    required this.end,
  });

  /// 'create' / 'update' / 'delete'
  final String kind;
  final String title;
  final DateTime start;
  final DateTime end;

  String get kindLabel => switch (kind) {
    'create' => '追加',
    'delete' => '削除',
    _ => '変更',
  };

  factory AiChangeItem.fromJson(Object? json) {
    final m = _map(json);
    return AiChangeItem(
      kind: m['kind'] as String? ?? 'update',
      title: m['title'] as String? ?? '',
      start: DateTime.parse(m['start'] as String).toLocal(),
      end: DateTime.parse(m['end'] as String).toLocal(),
    );
  }
}

/// AIの結果のうち、新しく追加した予定（[items] の番号 → 予定）。
///
/// 結果カードの「追加」の行と、同じタイトル・開始時刻の予定を結びつける。
Map<int, Block> createdByAi(List<AiChangeItem> items, List<Block> upserts) {
  final out = <int, Block>{};
  final used = <String>{};
  for (final (n, i) in items.indexed) {
    if (i.kind != 'create') continue;
    final b = upserts
        .where(
          (b) =>
              !used.contains(b.id) &&
              b.title == i.title &&
              b.start.isAtSameMomentAs(i.start),
        )
        .firstOrNull;
    if (b == null) continue;
    used.add(b.id);
    out[n] = b;
  }
  return out;
}

/// AIチャットの1回の結果。
@immutable
class AiChatResult {
  const AiChatResult({
    required this.reply,
    required this.changes,
    this.items = const [],
    this.usage,
    this.costPercent = 0,
    this.local = false,
    this.model,
  });

  final String reply;

  /// アプリが反映する変更。
  final ChangeSet changes;
  final List<AiChangeItem> items;
  final AiUsage? usage;

  /// この1回で、今日のAIの何%を使ったか。
  final double costPercent;

  /// AI を使わずにアプリで処理した。
  final bool local;

  /// 使ったモデルの名前（Haiku・Sonnet・Opus）。
  final String? model;

  factory AiChatResult.fromJson(Object? json) {
    final m = _map(json);
    return AiChatResult(
      reply: m['reply'] as String? ?? '',
      changes: changeSetFromJson(m['changes']),
      items: [
        for (final i in (m['items'] as List?) ?? const [])
          AiChangeItem.fromJson(i),
      ],
      usage: m['usage'] == null ? null : AiUsage.fromJson(m['usage']),
      costPercent: (m['costPercent'] as num?)?.toDouble() ?? 0,
      local: m['local'] == true,
      model: m['model'] as String?,
    );
  }
}

/// 「AIのおすすめ」の1件。
@immutable
class AiSuggestion {
  const AiSuggestion({
    required this.id,
    required this.icon,
    required this.text,
    required this.prompt,
  });

  final String id;

  /// 'calendar' / 'bulb' / 'leaf'
  final String icon;
  final String text;

  /// タップすると AI の入力欄に入る依頼文。
  final String prompt;

  IconData get iconData => switch (icon) {
    'leaf' => Icons.spa_outlined,
    'bulb' => Icons.lightbulb_outline_rounded,
    _ => Icons.event_available_outlined,
  };

  factory AiSuggestion.fromJson(Object? json) {
    final m = _map(json);
    return AiSuggestion(
      id: m['id'] as String? ?? '',
      icon: m['icon'] as String? ?? 'calendar',
      text: m['text'] as String? ?? '',
      prompt: m['prompt'] as String? ?? '',
    );
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'icon': icon,
    'text': text,
    'prompt': prompt,
  };
}

/// 保存された AI のおすすめ（AIで更新の結果）。
@immutable
class AiBrief {
  const AiBrief({
    required this.items,
    required this.at,
    this.briefsLeft,
    this.costPercent = 0,
  });

  final List<AiSuggestion> items;
  final DateTime at;
  final int? briefsLeft;

  /// このおすすめを作るのに使った、1日の AI の予算の割合（%）。分からなければ 0
  final double costPercent;
}

/// Googleカレンダーの予定を AI がどう扱うか（アドオン「Googleカレンダー連携」と AI の設定に出す）。
/// サーバー（functions/src/calendar.ts の isFromGoogle・toAiBlock）と同じ内容にする。
const googleEventsAiNote =
    'Googleカレンダーから取り込んだ予定の名前やメモは、AIに送りません。'
    'AIが確かめるのは、予定が入っている時間枠だけです（空き時間を探し、その時間に予定を重ねないため）。'
    'AIがGoogleの予定を動かしたり消したりすることもありません。終日の予定はAIに送りません。\n'
    'ラボカレで作ってGoogleに追加した予定は、ほかのラボカレの予定と同じように、名前も含めてAIが読みます。';

/// 「今日のAIの◯%」の数字（1%未満は小数1桁、それ以上は整数）。
/// ごくわずかでも使っていれば「0.0%」とは出さず、0.1% と出す。
String formatAiPercent(double v) =>
    v < 1 ? (v < 0.1 ? 0.1 : v).toStringAsFixed(1) : v.round().toString();

/// チャット履歴の1件。
@immutable
class AiMessage {
  const AiMessage({
    this.id = '',
    required this.role,
    required this.content,
    this.at,
  });

  /// 保存先での番号（1件ずつ消すのに使う）。
  final String id;

  /// 'user' / 'assistant'
  final String role;
  final String content;
  final DateTime? at;

  bool get isActivity => role == 'user' && content.startsWith(activityPrefix);
}

/// AI を介さない操作（［元に戻す］など）を履歴に残すときの印（サーバーと同じ）。
const activityPrefix = '［操作の記録］';

/// 画面に出すときは、AI 向けの注意書きを省く。
String activityText(String content) => content
    .replaceFirst(activityPrefix, '')
    .replaceFirst(RegExp(r'。[^。]*こと。$'), '。')
    .replaceFirst('ユーザーが画面の', '')
    .replaceFirst('ユーザーが', '');

/// AI の呼び出しの失敗（画面にそのまま出せる文）。
class AiException implements Exception {
  const AiException(this.message, {this.reason});

  final String message;

  /// 'plan_required' / 'budget' / 'rate' / 'busy' / 'brief_limit' など
  final String? reason;

  bool get needsPlan => reason == 'plan_required';

  @override
  String toString() => message;
}

/// サーバーの ChangeSet（日時は ISO 文字列）をアプリの ChangeSet にする。
ChangeSet changeSetFromJson(Object? json) {
  final m = _map(json);
  DateTime? date(Object? v) =>
      v is String && v.isNotEmpty ? DateTime.parse(v).toLocal() : null;
  return ChangeSet(
    upsertBlocks: [
      for (final raw in (m['upsertBlocks'] as List?) ?? const [])
        () {
          final b = _map(raw);
          return Block.fromMap(b['id'] as String, {
            ...b,
            'start': date(b['start']),
            'end': date(b['end']),
            'updatedAt': null,
          });
        }(),
    ],
    deleteBlockIds: [
      for (final id in (m['deleteBlockIds'] as List?) ?? const []) id as String,
    ],
    upsertTodos: [
      for (final raw in (m['upsertTodos'] as List?) ?? const [])
        () {
          final t = _map(raw);
          return Todo.fromMap(t['id'] as String, {
            ...t,
            'due': date(t['due']),
            'createdAt': date(t['createdAt']),
          });
        }(),
    ],
  );
}

Map<String, Object?> _map(Object? v) =>
    v is Map ? Map<String, Object?>.from(v) : const {};
