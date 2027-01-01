import 'package:cloud_functions/cloud_functions.dart';

import '../../../core/time_utils.dart';
import '../../../data/change_set.dart';
import '../../../data/models.dart';
import '../../scheduler/shift_engine.dart';
import 'ai_models.dart';
import 'ai_store.dart';

/// AI の割り込みの設定。
class AiInterrupt {
  const AiInterrupt({this.start = 'now', this.mode = 'slide'});

  /// 'now'（次の15分の区切りから）／'after_current'（今の予定が終わってから）
  final String start;

  /// 'slide'（後ろの予定をずらす）／'trim'（重なった分だけ削る）
  final String mode;

  Map<String, Object?> toJson() => {'start': start, 'mode': mode};
}

/// AIアシスタントのサーバー（Cloud Functions）とのやり取り。テスト・デモでは偽物に差し替える。
abstract class AiService {
  /// 今のプランと AI の残り（AI は使わない）。
  Future<AiStatus> status();

  /// 購入・復元の直後に、プランを読み直す。
  Future<AiStatus> refreshPlan();

  /// Web 版：有料プランの申し込み・変更の画面（Stripe）の URL。
  Future<String> webCheckoutUrl(AiPlan plan, {required String origin});

  /// Web 版：契約の管理（解約・カードの変更・領収書）の画面（Stripe）の URL。
  Future<String> webPortalUrl({required String origin});

  /// AIチャット。変更は返すだけで、反映はアプリが行う。
  /// [forceAi] なら、節約モードで読める依頼も必ず AI に任せる（［AIでやり直す］）。
  Future<AiChatResult> chat({
    required String message,
    required AiMode mode,
    required AiTone tone,
    AiInterrupt? interrupt,
    AiInterrupt prefs = const AiInterrupt(),
    bool forceAi = false,
  });

  /// AIで更新：その日の AI のおすすめを作る（サーバーが保存もする）。
  Future<AiBrief> brief({required DateTime day, required AiTone tone});

  /// ストイックのひと言。
  Future<String> quote({required String slot, List<String> recent = const []});
}

String dateKey(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// 時間帯（ストイックのひと言の区切り）。
String timeSlotOf(DateTime now) {
  final h = now.hour;
  if (h >= 5 && h < 11) return 'morning';
  if (h >= 11 && h < 17) return 'day';
  if (h >= 17 && h < 21) return 'evening';
  return 'night';
}

/// Stripe の画面の URL か（サーバーの返事がおかしくても、ほかのページへは移らない）。
bool isStripePage(String url) {
  final uri = Uri.tryParse(url);
  return uri != null &&
      uri.scheme == 'https' &&
      uri.host.endsWith('.stripe.com');
}

/// 本番：Firebase の callable（asia-northeast1）。
class CloudAiService implements AiService {
  CloudAiService({FirebaseFunctions? functions})
    : _functions =
          functions ?? FirebaseFunctions.instanceFor(region: 'asia-northeast1');

  final FirebaseFunctions _functions;
  static const _tz = 'Asia/Tokyo';

  Future<Object?> _call(String name, [Map<String, Object?>? data]) async {
    try {
      final callable = _functions.httpsCallable(
        name,
        options: HttpsCallableOptions(timeout: const Duration(seconds: 130)),
      );
      return (await callable.call<Object?>(data)).data;
    } on FirebaseFunctionsException catch (e) {
      final details = e.details is Map ? e.details as Map : const {};
      final reason = details['reason'] as String?;
      final message = switch (e.code) {
        'unauthenticated' => 'サインインし直してください',
        'internal' ||
        'unknown' when (e.message ?? '').isEmpty => 'AIの処理中にエラーが発生しました',
        _ => e.message ?? 'AIの処理中にエラーが発生しました',
      };
      throw AiException(message, reason: reason);
    } catch (_) {
      throw const AiException('通信できませんでした。電波のよい所でもう一度お試しください');
    }
  }

  @override
  Future<AiStatus> status() async => AiStatus.fromJson(await _call('aiStatus'));

  @override
  Future<AiStatus> refreshPlan() async =>
      AiStatus.fromJson(await _call('aiRefreshPlan'));

  @override
  Future<String> webCheckoutUrl(AiPlan plan, {required String origin}) =>
      _page('webCheckout', {'plan': plan.name, 'origin': origin});

  @override
  Future<String> webPortalUrl({required String origin}) =>
      _page('webPortal', {'origin': origin});

  Future<String> _page(String name, Map<String, Object?> data) async {
    final r = await _call(name, data);
    final url = (r is Map ? r['url'] as String? : null) ?? '';
    if (!isStripePage(url)) {
      throw const AiException('お支払いの画面を開けませんでした');
    }
    return url;
  }

  @override
  Future<AiChatResult> chat({
    required String message,
    required AiMode mode,
    required AiTone tone,
    AiInterrupt? interrupt,
    AiInterrupt prefs = const AiInterrupt(),
    bool forceAi = false,
  }) async => AiChatResult.fromJson(
    await _call('aiChat', {
      'message': message,
      'tz': _tz,
      'aiMode': mode.name,
      'tone': tone.name,
      'interrupt': ?interrupt?.toJson(),
      'interruptPrefs': prefs.toJson(),
      if (forceAi) 'forceAi': true,
    }),
  );

  @override
  Future<AiBrief> brief({required DateTime day, required AiTone tone}) async {
    final r = await _call('aiBrief', {
      'date': dateKey(day),
      'tz': _tz,
      'tone': tone.name,
    });
    final m = r is Map ? r : const {};
    return AiBrief(
      items: [
        for (final i in (m['suggestions'] as List?) ?? const [])
          AiSuggestion.fromJson(i),
      ],
      at:
          DateTime.tryParse(m['at'] as String? ?? '')?.toLocal() ??
          DateTime.now(),
      briefsLeft: (m['briefsLeft'] as num?)?.toInt(),
      costPercent: (m['costPercent'] as num?)?.toDouble() ?? 0,
    );
  }

  @override
  Future<String> quote({
    required String slot,
    List<String> recent = const [],
  }) async {
    final r = await _call('aiQuote', {'slot': slot, 'recent': recent});
    return (r is Map ? r['quote'] as String? : null) ?? '';
  }
}

/// デモモード：AI を呼ばず、簡単な決まりで動く（App Store の審査・スクリーンショット・テスト用）。
class DemoAiService implements AiService {
  DemoAiService({
    required this.getBlocks,
    required this.now,
    required this.newId,
    required this.store,
    this.plan = AiPlan.none,
  });

  final Future<List<Block>> Function(DateTime from, DateTime to) getBlocks;
  final DateTime Function() now;
  final String Function() newId;
  final MemoryAiStore store;
  AiPlan plan;

  /// 続いている契約（契約中の画面の見本・テスト用）。
  List<PlanSubscription> subscriptions = const [];

  /// Web で申し込めるか（本物では、サーバーが決める）。
  bool webPurchase = false;
  int _used = 0;

  AiStatus get _status => AiStatus(
    plan: plan,
    usage: AiUsage(remainingPercent: plan.hasAi ? 100 - _used : 0),
    briefsLeft: plan.hasAi ? null : 0,
    modes: plan.hasAi ? AiMode.offered : const [],
    subscriptions: subscriptions,
    webPurchase: webPurchase,
  );

  void _requirePlan() {
    if (!plan.hasAi) {
      throw AiException(
        plan.isPaid ? 'AIアシスタントはライト以上のプランで使えます' : 'AIアシスタントは有料プランで使えます',
        reason: 'plan_required',
      );
    }
  }

  @override
  Future<AiStatus> status() async => _status;

  @override
  Future<AiStatus> refreshPlan() async => _status;

  @override
  Future<String> webCheckoutUrl(AiPlan plan, {required String origin}) async =>
      throw const AiException('デモでは申し込めません');

  @override
  Future<String> webPortalUrl({required String origin}) async =>
      throw const AiException('デモでは開けません');

  @override
  Future<AiChatResult> chat({
    required String message,
    required AiMode mode,
    required AiTone tone,
    AiInterrupt? interrupt,
    AiInterrupt prefs = const AiInterrupt(),
    bool forceAi = false,
  }) async {
    _requirePlan();
    final stoic = tone == AiTone.stoic;
    if (RegExp(r'[?？]|教えて|確認|分析').hasMatch(message)) {
      const reply =
          'デモモードでは予定の分析はできません。'
          'サインインして有料プランに加入すると、AIが予定を読んで答えます。';
      store.addExchange(message, reply);
      return const AiChatResult(reply: reply, changes: ChangeSet());
    }
    final m = RegExp(r'(\d+)\s*(分|時間)').firstMatch(message);
    final minutes = m == null
        ? 30
        : (int.parse(m.group(1)!) * (m.group(2) == '時間' ? 60 : 1)).clamp(
            15,
            240,
          );
    final title = message
        .replaceAll(RegExp(r'\d+\s*(分|時間)'), '')
        .replaceAll(RegExp(r'(を|で)?(入れて|追加して|やる|したい)[。！!]*$'), '')
        .trim();
    final t = now();
    final day = dateOnly(t);
    final blocks = await getBlocks(day, addDays(day, 1));
    final duration = Duration(minutes: minutes);
    final start = ShiftEngine.findNextSlot(
      blocks,
      from: ceilTo(t),
      duration: duration,
      dayEnd: dayEndOf(day),
    );
    if (start == null) {
      const reply = '今日はもう入る空き時間がありませんでした。';
      store.addExchange(message, reply);
      return const AiChatResult(reply: reply, changes: ChangeSet());
    }
    final block = Block(
      id: newId(),
      title: title.isEmpty ? 'やること' : title,
      start: start,
      end: start.add(duration),
      kind: BlockKind.flex,
      addonId: aiAddonId,
    );
    final range = formatRange(block.start, block.end);
    final reply = stoic
        ? '$range ${block.title}を入れた。始めたら、最後までやり切ろう。'
        : '$range に「${block.title}」を入れました。';
    _used = (_used + 3).clamp(0, 99);
    store.addExchange(message, reply);
    return AiChatResult(
      reply: reply,
      changes: ChangeSet(upsertBlocks: [block]),
      items: [
        AiChangeItem(
          kind: 'create',
          title: block.title,
          start: block.start,
          end: block.end,
        ),
      ],
      usage: _status.usage,
      costPercent: 3,
      model: 'Haiku',
    );
  }

  @override
  Future<AiBrief> brief({required DateTime day, required AiTone tone}) async {
    _requirePlan();
    final brief = AiBrief(
      items: [
        AiSuggestion(
          id: 'ai-0',
          icon: 'bulb',
          text: tone == AiTone.stoic
              ? '午前の空きに、いちばん重いタスクを置こう。'
              : '午前の空き時間に、集中が必要な作業を入れてみませんか？',
          prompt: '午前の空き時間に集中する作業を60分入れて',
        ),
        AiSuggestion(
          id: 'ai-1',
          icon: 'leaf',
          text: tone == AiTone.stoic
              ? '会議のあとに15分、リカバリーを入れよう。'
              : '会議のあとに15分、ひと息つく時間をとりましょう。',
          prompt: '会議のあとに15分の休憩を入れて',
        ),
      ],
      at: now(),
      briefsLeft: null,
      costPercent: 1,
    );
    store.saveBrief(dateKey(day), tone, brief);
    return brief;
  }

  @override
  Future<String> quote({
    required String slot,
    List<String> recent = const [],
  }) async {
    _requirePlan();
    return switch (slot) {
      'morning' => '朝の15分が、一日の勝ち筋を決める。',
      'day' => '迷ったら、目の前の一枠を片付けよう。',
      'evening' => '今日積んだ分は、明日の自分が受け取る。',
      _ => '眠ることも、明日のための訓練だ。',
    };
  }
}
