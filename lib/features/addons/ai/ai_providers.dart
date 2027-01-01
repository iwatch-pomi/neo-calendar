import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/app_platform.dart';
import '../../../core/env.dart';
import '../../../data/models.dart';
import '../../../data/providers.dart';
import 'ai_models.dart';
import 'ai_service.dart';
import 'ai_store.dart';
import 'billing_service.dart';
import 'plan_contract.dart';

/// デモモードの AI の履歴（アプリを閉じるまで残す）。
final demoAiStoreProvider = Provider<MemoryAiStore>((ref) => MemoryAiStore());

final aiStoreProvider = Provider<AiStore>((ref) {
  if (ref.watch(demoModeProvider)) return ref.watch(demoAiStoreProvider);
  final user = ref.watch(currentUserProvider).value;
  if (user == null) throw StateError('サインイン前に AI の履歴へアクセスしました');
  return FirestoreAiStore(uid: user.uid);
});

/// デモモードの AI（購入すると、そのプランになる）。
final demoAiServiceProvider = Provider<DemoAiService>((ref) {
  return DemoAiService(
    getBlocks: (from, to) => ref.read(repositoryProvider).getBlocks(from, to),
    now: ref.read(clockProvider),
    newId: ref.read(idGeneratorProvider),
    store: ref.read(demoAiStoreProvider),
  );
});

final aiServiceProvider = Provider<AiService>((ref) {
  if (ref.watch(demoModeProvider)) return ref.watch(demoAiServiceProvider);
  return CloudAiService();
});

final billingServiceProvider = Provider<BillingService>((ref) {
  if (ref.watch(demoModeProvider)) {
    return DemoBillingService(
      onPurchased: (plan) {
        ref.read(demoAiServiceProvider).plan = plan;
        ref.read(aiStatusNotifierProvider).recheck();
      },
    );
  }
  if (kIsWeb) return WebBillingService(ai: ref.watch(aiServiceProvider));
  final user = ref.watch(currentUserProvider).value;
  return RevenueCatBillingService(
    // App Store と Google Play で、RevenueCat の公開 API キーが別になる
    apiKey: AppPlatform.current == AppPlatform.android
        ? Env.revenueCatAndroidApiKey
        : Env.revenueCatIosApiKey,
    uid: user?.uid ?? '',
  );
});

/// アカウント（[uid]）の、今のプランと AI の残り。AI を使うたびに、返ってきた残りで更新する。
///
/// アカウントごとに別々に持つ。1つにまとめると、切り替えた直後にサーバーに聞けなかったとき、
/// 前のアカウントの「未加入」や「加入中」が残って見えてしまう。
class AiStatusNotifier extends AsyncNotifier<AiStatus> {
  AiStatusNotifier(this.uid);
  final String? uid;

  @override
  Future<AiStatus> build() async {
    final s = await ref.watch(aiServiceProvider).status();
    _notice(s);
    return s;
  }

  /// 二重の契約・支払いの失敗があれば、ホームの上で知らせる。
  void _notice(AiStatus s) {
    if (_current) ref.read(contractNoticeProvider.notifier).update(uid, s);
  }

  /// サーバーの返事は、今サインインしているアカウントのもの。
  bool get _current =>
      ref.mounted && ref.read(currentUserProvider).value?.uid == uid;

  void setUsage(AiUsage usage) {
    if (!_current) return;
    final s = state.value;
    if (s != null) state = AsyncData(s.copyWith(usage: usage));
  }

  void setBriefsLeft(int? left) {
    if (!_current) return;
    final s = state.value;
    if (s != null && left != null) {
      state = AsyncData(s.copyWith(briefsLeft: left));
    }
  }

  /// 購入・復元の直後に、サーバーでプランを読み直す。
  Future<AiStatus> refreshPlan() async {
    final s = await ref.read(aiServiceProvider).refreshPlan();
    // 待っているあいだにアカウントが変わったら、画面には反映しない
    if (_current) state = AsyncData(s);
    _notice(s);
    return s;
  }

  /// 今のプラン（読み込み中なら待つ）。
  Future<AiStatus> load() => future;

  /// サーバーに聞き直す。
  void recheck() {
    if (ref.mounted) ref.invalidateSelf();
  }
}

final _aiStatusByUser = AsyncNotifierProvider.autoDispose
    .family<AiStatusNotifier, AiStatus, String?>(AiStatusNotifier.new);

String? _watchUid(Ref ref) =>
    ref.watch(currentUserProvider.select((u) => u.value?.uid));

/// 今サインインしているアカウントの、プランと AI の残り。
final aiStatusProvider = Provider<AsyncValue<AiStatus>>(
  (ref) => ref.watch(_aiStatusByUser(_watchUid(ref))),
);

/// [aiStatusProvider] を読み直す・書き換えるための入口。
final aiStatusNotifierProvider = Provider<AiStatusNotifier>(
  (ref) => ref.watch(_aiStatusByUser(_watchUid(ref)).notifier),
);

/// クイックボタンの初期値。
const defaultQuickActions = ['15分延長', '割り込み30分', '今のをスキップ', '今日の残りを組み直して'];
const maxQuickActions = 8;
const maxQuickActionLength = 30;
const maxInstructionsLength = 500;

/// AIアシスタントの設定（addonSettings/ai_assistant の config。端末間で共有する）。
class AiConfig {
  const AiConfig({
    this.consent = false,
    this.instructions = '',
    this.tone = AiTone.soft,
    this.quote = true,
    this.mode = AiMode.save,
    this.quickActions = defaultQuickActions,
    this.interrupt = const AiInterrupt(),
    this.newBlockFixed = false,
  });

  /// 予定などを AI の処理のために送ることに同意したか。
  final bool consent;

  /// AI へのカスタム指示（毎回 AI に渡す）。
  final String instructions;
  final AiTone tone;

  /// ストイックの口調のとき、ホームに時間帯のひと言を出すか。
  final bool quote;
  final AiMode mode;
  final List<String> quickActions;
  final AiInterrupt interrupt;

  /// AIが追加する予定を「ずらせない予定」にするか（false ならずらせる予定）。
  final bool newBlockFixed;

  BlockKind get newBlockKind =>
      newBlockFixed ? BlockKind.fixed : BlockKind.flex;

  factory AiConfig.fromMap(Map<String, Object?> m) => AiConfig(
    consent: m['consent'] == true,
    instructions: m['instructions'] as String? ?? '',
    tone: AiTone.parse(m['tone']),
    quote: m['quote'] != false,
    mode: AiMode.parse(m['mode']),
    quickActions: m['quickActions'] is List
        ? normalizeQuickActions(m['quickActions'] as List)
        : defaultQuickActions,
    interrupt: AiInterrupt(
      start: m['interruptStart'] == 'after_current' ? 'after_current' : 'now',
      mode: m['interruptMode'] == 'trim' ? 'trim' : 'slide',
    ),
    newBlockFixed: m['newBlockKind'] == 'fixed',
  );
}

final aiConfigProvider = Provider<AiConfig>((ref) {
  final all = ref.watch(addonConfigProvider).value ?? const {};
  return AiConfig.fromMap(all[aiAddonId] ?? const {});
});

/// 設定を保存する（渡したキーだけ上書き）。
Future<void> saveAiConfig(WidgetRef ref, Map<String, Object?> values) =>
    ref.read(repositoryProvider).setAddonConfig(aiAddonId, values);

/// 空・重複・長すぎるものを除き、最大数までにそろえる。
List<String> normalizeQuickActions(List<Object?> list) {
  final out = <String>[];
  for (final v in list) {
    if (v is! String) continue;
    final s = v.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (s.isEmpty || s.length > maxQuickActionLength || out.contains(s)) {
      continue;
    }
    out.add(s);
    if (out.length >= maxQuickActions) break;
  }
  return out;
}
