import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/app_platform.dart';
import '../../../core/env.dart';
import '../../../core/open_url.dart';
import '../../../core/settings.dart';
import '../../../core/theme.dart';
import '../../../core/undo.dart';
import '../../../core/widgets.dart';
import '../../../data/providers.dart';
import 'ai_models.dart';
import 'ai_providers.dart';
import 'ai_training_note.dart';
import 'billing_service.dart';
import 'plan_contract.dart';

/// 予定などを AI の処理のために外部（Anthropic）へ送る前に、同意をもらう（App Store の審査ガイドライン 5.1.2）。
/// 同意したら true。
Future<bool> ensureAiConsent(BuildContext context, WidgetRef ref) async {
  if (ref.read(aiConfigProvider).consent) return true;
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('AIにデータを送ります'),
      content: const SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AiTrainingNote(),
              SizedBox(height: 16),
              Text(
                'AIアシスタントを使うと、返事を作るために次の情報を送ります。\n\n'
                '・あなたが入力した依頼の文と、直近の会話\n'
                '・予定と ToDo のタイトル・日時（AI が読むのに必要な期間だけ。Googleカレンダーから取り込んだ予定は名前を送らず、時間枠だけ）\n'
                '・AIへのカスタム指示\n\n'
                '送り先：Anthropic, PBC（米国。AI「Claude」の提供元）\n\n'
                '同意はあとから「AIアシスタントの設定」で取り消せます。',
                style: TextStyle(height: 1.6),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('同意しない'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: const Text('同意して使う'),
        ),
      ],
    ),
  );
  if (ok != true) return false;
  await saveAiConfig(ref, {'consent': true});
  return true;
}

/// 有料プランの画面を開く。[initial] は最初に選んでおくプラン。
///
/// 閉じたあとプランが変わっていなければ、サーバーに聞き直す。購入の直後は、サーバーへの
/// 反映が数秒遅れることがあり、そのまま戻ると「有料プランが必要です」と出てしまうため。
Future<void> openPaywall(BuildContext context, {AiPlan? initial}) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final before = container.read(aiStatusProvider).value?.plan;
  await Navigator.of(context).push(
    MaterialPageRoute<void>(builder: (_) => AiPaywallScreen(initial: initial)),
  );
  if (container.read(aiStatusProvider).value?.plan != before) return;
  try {
    await container.read(aiStatusNotifierProvider).refreshPlan();
  } catch (_) {
    // 通信できなければ、今までのプランのまま
  }
}

/// サーバーに聞き直した今のプラン。[tries] 回まで、[want]（買ったプラン。なければどれかの有料プラン）
/// 以上になるまで少し待って聞き直す（購入の直後は、App Store・Google Play からの反映が遅れることがある）。
Future<AiStatus> refreshPlanUntil(
  AiStatusNotifier notifier, {
  AiPlan? want,
  int tries = 1,
  Duration wait = const Duration(seconds: 2),
}) async {
  final least = want ?? AiPlan.mini;
  var status = await notifier.refreshPlan();
  for (var i = 1; i < tries && status.plan.index < least.index; i++) {
    await Future<void>.delayed(wait);
    status = await notifier.refreshPlan();
  }
  return status;
}

/// サーバーでプランを確かめられなかったとき（購入が消えたわけではないと伝える）。
const planUnknownMessage =
    '加入しているプランを確認できませんでした。加入が取り消されたという意味ではありません。'
    '通信できるところで、もう一度お試しください。';

final _offersProvider = FutureProvider.autoDispose<List<PlanOffer>>(
  (ref) => ref.read(billingServiceProvider).offers(),
);

/// 有料プランの選択と購入。
class AiPaywallScreen extends ConsumerStatefulWidget {
  const AiPaywallScreen({super.key, this.initial});

  /// 最初に選んでおくプラン（なければおすすめのプラン）。
  final AiPlan? initial;

  @override
  ConsumerState<AiPaywallScreen> createState() => _AiPaywallScreenState();
}

class _AiPaywallScreenState extends ConsumerState<AiPaywallScreen> {
  late AiPlan _selected = widget.initial ?? AiPlan.recommended;
  bool _busy = false;

  /// [want]：買ったプラン。[tries]：そのプランになったことをサーバーに確かめる回数。
  Future<void> _run(
    Future<void> Function() action,
    String done, {
    AiPlan? want,
    int tries = 1,
  }) async {
    final notifier = ref.read(aiStatusNotifierProvider);
    final prefs = ref.read(sharedPreferencesProvider);
    final user = ref.read(currentUserProvider).value;
    final billing = ref.read(billingServiceProvider);
    final here = billing.store;
    // ストアの購入は端末（Apple ID など）に付くので、別のアカウントのものでないか確かめる。Web は関係ない
    final onDevice = here != PlanStore.web;
    if (onDevice && !await _confirmAccount(prefs, user?.uid)) return;
    if (!mounted) return;
    setState(() => _busy = true);
    try {
      if (want != null) {
        // 買う直前に、ほかの場所（Web・App Store）で契約していないかをサーバーに確かめる。
        // 画面を開いたあとに、ほかの端末で買っていることがあるため。確かめられなければ買わせない
        final now = await notifier.refreshPlan();
        final elsewhere = contractElsewhere(now, here);
        if (elsewhere != null) {
          if (mounted) {
            showMessage(
              context,
              '${storeLabel(elsewhere.store, here: here)} で契約中です。二重に請求されないよう、加入を止めました',
            );
          }
          return;
        }
      }
      await action();
      if (want != null && billing is WebBillingService) {
        // Stripe の画面へ移る。戻ってきたら web_purchase_return.dart が続きを行う。
        // ブラウザの「戻る」でこの画面に戻ることもあるので、少し待ってボタンを戻す
        await Future<void>.delayed(const Duration(seconds: 8));
        return;
      }
      final status = await refreshPlanUntil(notifier, want: want, tries: tries);
      if (onDevice && user != null) {
        // Web で契約している人は、この端末の購入の持ち主ではない
        final bought =
            status.subscriptions.isEmpty || contractHere(status, here) != null;
        if (status.plan.isPaid && bought) {
          await PurchaseOwner.save(prefs, uid: user.uid, email: user.email);
        } else {
          await PurchaseOwner.forget(prefs, user.uid);
        }
      }
      if (!mounted) return;
      if (want != null && status.plan.index > want.index) {
        // 下のプランへの変更は、次の更新日から（それまでは今のプランを使える）
        showMessage(
          context,
          '${want.label}プランへの変更を受け付けました。次の更新日までは${status.plan.label}プランを使えます',
        );
        Navigator.of(context).pop();
      } else if (status.plan.index >= (want ?? AiPlan.mini).index) {
        showMessage(context, '${status.plan.label}プランになりました');
        Navigator.of(context).pop();
      } else {
        showMessage(context, done);
      }
    } on BillingException catch (e) {
      if (!mounted || e.cancelled) return;
      if (e.otherAccount) {
        await _explain(e.message);
      } else {
        showMessage(context, e.message);
      }
    } on AiException catch (e) {
      if (mounted) showMessage(context, e.message);
    } catch (e) {
      debugPrint('購入の処理に失敗しました: $e');
      if (mounted) {
        showMessage(context, 'うまくいきませんでした。購入できているときは「購入を復元」をお試しください');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// 契約の管理（解約・支払い方法の変更）の画面を開く。
  Future<void> _manage() async {
    final billing = ref.read(billingServiceProvider);
    setState(() => _busy = true);
    try {
      final url = await billing.manageUrl();
      if (!mounted) return;
      if (billing is WebBillingService) {
        billing.open(url);
        await Future<void>.delayed(const Duration(seconds: 8));
      } else {
        await openUrl(context, url);
      }
    } on AiException catch (e) {
      if (mounted) showMessage(context, e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// この端末で、ラボカレの別のアカウントで加入しているときは、続ける前に確かめる。
  Future<bool> _confirmAccount(SharedPreferences? prefs, String? uid) async {
    final owner = PurchaseOwner.read(prefs);
    if (owner == null || owner.uid == uid) return true;
    final who = owner.label.isEmpty ? '' : '（${owner.label}）';
    final go = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('別のアカウントで加入しています'),
        content: Text(
          'この端末では、ラボカレの別のアカウント$whoで有料プランに加入しました。\n\n'
          '有料プランは、加入したときのアカウントで使えます。'
          '使うには、設定からサインアウトして、そのアカウントでサインインし直してください。',
          style: const TextStyle(height: 1.6),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('このまま続ける'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('やめる'),
          ),
        ],
      ),
    );
    return go == true;
  }

  Future<void> _explain(String message) => showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('別のアカウントで使われています'),
      content: Text(message, style: const TextStyle(height: 1.6)),
      actions: [
        FilledButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('閉じる'),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final neo = context.neo;
    final offers = ref.watch(_offersProvider);
    final status = ref.watch(aiStatusProvider);
    // 今のプランが分からないうちは、購入させない（加入済みの人が、もう一度買わないように）
    final known = status.hasValue;
    final email = ref.watch(currentUserProvider).value?.email;
    final current = status.value?.plan ?? AiPlan.none;
    final billing = ref.read(billingServiceProvider);
    final here = billing.store;
    final canPurchase = billing.canPurchase(status.value);
    final subs = status.value?.subscriptions ?? const <PlanSubscription>[];
    final elsewhere = contractElsewhere(status.value, here);
    // Web の支払いに失敗しているときは、新しく買わずに、支払い方法を直してもらう
    final unpaid =
        here == PlanStore.web &&
        (contractHere(status.value, here)?.billingIssue ?? false);

    final list = offers.value ?? const <PlanOffer>[];
    final selected = list.where((o) => o.plan == _selected).firstOrNull;

    return Scaffold(
      appBar: AppBar(title: const Text('有料プラン')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        children: [
          Text(
            'どの有料プランでも、Googleカレンダー連携（Googleの予定の取り込みと、変更の反映）を使えます。'
            'ライトでは、話しかけるだけで AI が予定を組み立て・ずらし・振り返ります。',
            style: TextStyle(color: neo.subtle, height: 1.6, fontSize: 13),
          ),
          const SizedBox(height: 8),
          Text(
            '有料プランは、今サインインしているアカウント${email == null ? '' : '（$email）'}に付きます。'
            'Web 版やほかの端末でも、同じアカウントでサインインすると使えます。',
            key: const ValueKey('paywall-account'),
            style: TextStyle(color: neo.ink, height: 1.6, fontSize: 13),
          ),
          if (!known && status.hasError)
            NeoCard(
              key: const ValueKey('paywall-unknown'),
              margin: const EdgeInsets.only(top: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    planUnknownMessage,
                    style: TextStyle(color: neo.ink, height: 1.6, fontSize: 13),
                  ),
                  TextButton(
                    onPressed: () =>
                        ref.read(aiStatusNotifierProvider).recheck(),
                    child: const Text('もう一度確かめる'),
                  ),
                ],
              ),
            ),
          if (isDoubleBilled(status.value))
            NeoCard(
              key: const ValueKey('paywall-double'),
              margin: const EdgeInsets.only(top: 12),
              color: const Color(0xFFFDECEA),
              child: Text(
                '${{for (final s in subs) storeLabel(s.store, here: here)}.join(' と ')} の両方で契約していて、両方に請求されています。'
                'どちらか1つを解約してください。\n'
                '${{for (final s in subs) '・${storeLabel(s.store, here: here)}：${manageWhere(s.store, here: here)}'}.join('\n')}',
                // 背景の色は着せかえで変わらないので、文字の色も決めておく
                style: const TextStyle(
                  color: Color(0xFF5F2120),
                  height: 1.6,
                  fontSize: 13,
                ),
              ),
            ),
          for (final s in subs)
            _ContractCard(
              subscription: s,
              here: here,
              now: ref.read(clockProvider)(),
              onManage: s.store == here && !_busy ? _manage : null,
            ),
          const SizedBox(height: 12),
          if (offers.isLoading)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (offers.hasError || list.isEmpty)
            NeoCard(
              child: Text(
                'プランを読み込めませんでした。時間をおいてもう一度お試しください。',
                style: TextStyle(color: neo.subtle),
              ),
            )
          else
            for (final o in list)
              _PlanCard(
                offer: o,
                selected: o.plan == _selected,
                current: o.plan == current,
                onTap: () => setState(() => _selected = o.plan),
              ),
          const SizedBox(height: 12),
          if (!canPurchase && subs.isEmpty) ...[
            NeoCard(
              key: const ValueKey('ai-web-purchase'),
              color: neo.primarySoft,
              child: Text(
                webPurchaseMessage,
                style: TextStyle(color: neo.ink, height: 1.6, fontSize: 13),
              ),
            ),
            const SizedBox(height: 4),
            TextButton(
              onPressed: _busy
                  ? null
                  : () => _run(billing.restore, 'まだ有料プランに加入していません'),
              child: const Text('加入状況を確かめる'),
            ),
          ] else ...[
            FilledButton(
              key: const ValueKey('ai-purchase'),
              onPressed:
                  _busy ||
                      !known ||
                      !canPurchase ||
                      elsewhere != null ||
                      unpaid ||
                      selected == null ||
                      selected.plan == current
                  ? null
                  : () => _run(
                      () => billing.purchase(selected),
                      '購入を確認しています。反映まで少しお待ちください',
                      want: selected.plan,
                      tries: 4,
                    ),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(
                  elsewhere != null
                      ? '${storeLabel(elsewhere.store, here: here)} で契約中'
                      : unpaid
                      ? 'お支払い方法を直してください'
                      : selected == null
                      ? 'プランを選んでください'
                      : selected.plan == current
                      ? '加入中のプランです'
                      : '${selected.plan.label}に${current.isPaid ? '変更' : '加入'}（${selected.priceLabel}/月）',
                ),
              ),
            ),
            const SizedBox(height: 4),
            if (here != PlanStore.web)
              TextButton(
                onPressed: _busy
                    ? null
                    : () => _run(billing.restore, '復元できる購入はありませんでした'),
                child: const Text('購入を復元'),
              ),
            const SizedBox(height: 8),
            Text(
              [
                ...AppPlatform.current.billingNotes,
                'AI を使える量はプランごとに決まっており、毎日0時・毎月1日に戻ります。',
                'ミニは Googleカレンダー連携だけのプランです（AIアシスタントは使えません）。',
              ].map((t) => '・$t').join('\n'),
              style: TextStyle(color: neo.subtle, fontSize: 11.5, height: 1.6),
            ),
          ],
          const SizedBox(height: 8),
          Wrap(
            alignment: WrapAlignment.center,
            children: [
              TextButton(
                key: const ValueKey('paywall-terms'),
                onPressed: () => openUrl(context, Env.termsUrl),
                child: Text(
                  AppPlatform.current == AppPlatform.ios
                      ? '利用規約（EULA）'
                      : '利用規約',
                ),
              ),
              TextButton(
                key: const ValueKey('paywall-privacy'),
                onPressed: () => openUrl(context, Env.privacyPolicyUrl),
                child: const Text('プライバシーポリシー'),
              ),
              if (here == PlanStore.web && canPurchase)
                TextButton(
                  key: const ValueKey('paywall-legal'),
                  onPressed: () => openUrl(context, Env.legalNoticeUrl),
                  child: const Text('特定商取引法に基づく表記'),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// 続いている契約の1つ：どこで契約しているか、次の更新日、管理する場所。
class _ContractCard extends StatelessWidget {
  const _ContractCard({
    required this.subscription,
    required this.here,
    required this.now,
    required this.onManage,
  });

  final PlanSubscription subscription;
  final PlanStore here;
  final DateTime now;
  final VoidCallback? onManage;

  @override
  Widget build(BuildContext context) {
    final neo = context.neo;
    final s = subscription;
    final mine = s.store == here;
    return NeoCard(
      key: ValueKey('contract-${s.store.name}'),
      margin: const EdgeInsets.only(top: 12),
      color: neo.primarySoft,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${storeLabel(s.store, here: here)} で契約中',
            style: TextStyle(
              color: neo.ink,
              fontWeight: FontWeight.w700,
              fontSize: 15,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            [
              contractSummary(s, now),
              if (!mine) elsewhereMessage(s, here: here),
            ].join('\n'),
            style: TextStyle(color: neo.ink, height: 1.6, fontSize: 13),
          ),
          if (mine)
            TextButton(
              key: const ValueKey('contract-manage'),
              style: TextButton.styleFrom(padding: EdgeInsets.zero),
              onPressed: onManage,
              child: Text(s.billingIssue ? 'お支払い方法を直す' : '契約を管理（変更・解約）'),
            ),
        ],
      ),
    );
  }
}

class _PlanCard extends StatelessWidget {
  const _PlanCard({
    required this.offer,
    required this.selected,
    required this.current,
    required this.onTap,
  });

  final PlanOffer offer;
  final bool selected;
  final bool current;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final neo = context.neo;
    final plan = offer.plan;
    return NeoCard(
      onTap: onTap,
      color: selected ? neo.primarySoft : null,
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                selected
                    ? Icons.radio_button_checked_rounded
                    : Icons.radio_button_unchecked_rounded,
                color: selected ? neo.primary : neo.subtle,
                size: 20,
              ),
              const SizedBox(width: 8),
              Text(
                plan.label,
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 16,
                  color: neo.ink,
                ),
              ),
              if (plan == AiPlan.recommended) ...[
                const SizedBox(width: 6),
                Pill(label: 'おすすめ', color: neo.primary),
              ],
              if (current) ...[
                const SizedBox(width: 6),
                Pill(label: '加入中', color: neo.subtle),
              ],
              const Spacer(),
              Text(
                '${offer.priceLabel}/月',
                style: TextStyle(fontWeight: FontWeight.w700, color: neo.ink),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Padding(
            padding: const EdgeInsets.only(left: 28),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  plan.tagline,
                  style: TextStyle(fontSize: 12.5, color: neo.ink),
                ),
                for (final f in plan.features)
                  Text(
                    '・$f',
                    style: TextStyle(
                      fontSize: 12,
                      color: neo.subtle,
                      height: 1.5,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
