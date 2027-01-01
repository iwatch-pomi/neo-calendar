import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'ai_models.dart';

// 「どこで契約しているか」の決まりと文言。
//
// アカウントは iPhone と Web で共通なので、Web で契約中の人が iPhone でもう一度買う（またはその逆）と、
// 二重に請求される。続いている契約がほかの場所にあれば、ここからの購入を止めて、どこで契約中かを伝える。
//
// iPhone 版には、ほかの OS やストアの名前を出さない（App Store の審査 Guideline 2.3.10）。
// また、Web での購入へは誘導しない（3.1.1・3.1.3）。契約中の人に、管理する場所を伝えるだけにする。

/// 契約した場所の名前。[here] は今の端末で買う場所。
String storeLabel(PlanStore store, {required PlanStore here}) =>
    switch (store) {
      PlanStore.web => 'Web',
      PlanStore.appStore => 'App Store',
      PlanStore.playStore =>
        here == PlanStore.appStore ? 'ほかの端末のストア' : 'Google Play',
    };

/// ほかの場所で続いている契約（あれば、[here] では買えない）。
PlanSubscription? contractElsewhere(AiStatus? status, PlanStore here) =>
    status?.subscriptions.where((s) => s.store != here).firstOrNull;

/// [here] で続いている契約。
PlanSubscription? contractHere(AiStatus? status, PlanStore here) =>
    status?.subscriptions.where((s) => s.store == here).firstOrNull;

/// 2か所以上で、どちらも自動で更新される（二重に請求されている）。
bool isDoubleBilled(AiStatus? status) =>
    (status?.subscriptions ?? const <PlanSubscription>[])
        .where((s) => s.willRenew)
        .map((s) => s.store)
        .toSet()
        .length >
    1;

String _day(DateTime d) => '${d.year}/${d.month}/${d.day}';

/// 契約の今の様子（例：「ライトプラン・次の更新日 2027/3/1」）。
String contractSummary(PlanSubscription s, DateTime now) {
  final until = s.expiresAt;
  final plan = '${s.plan.label}プラン';
  if (s.billingIssue) {
    return until != null && until.isAfter(now)
        ? '$plan・更新のお支払いができませんでした。${_day(until)} までにお支払い方法を直すと、そのまま使えます。'
        : '$plan・お支払いを確認できないため、今は使えません。お支払い方法を直すと、また使えます。';
  }
  if (until == null) return plan;
  return s.willRenew
      ? '$plan・次の更新日 ${_day(until)}'
      : '$plan・解約済み（${_day(until)} まで使えます。このあとの請求はありません）';
}

/// 変更・解約をする場所（文の途中に入れる）。
String manageWhere(PlanStore store, {required PlanStore here}) =>
    switch (store) {
      PlanStore.web => 'Web 版のラボカレの「設定」＞「有料プラン」＞「契約を管理」',
      PlanStore.appStore => 'iPhone の「設定」＞ Apple ID ＞「サブスクリプション」',
      PlanStore.playStore =>
        here == PlanStore.appStore
            ? '加入した端末のストアの「定期購入」'
            : 'Google Play ストアの「お支払いと定期購入」',
    };

/// ほかの場所で契約中のとき、ここで買えない理由と、次にできること。
String elsewhereMessage(PlanSubscription s, {required PlanStore here}) {
  final where = manageWhere(s.store, here: here);
  return '同じアカウントなら、ここでもそのまま使えます。二重に請求されないよう、ここからの加入は止めています。\n'
      '${s.willRenew || s.billingIssue ? 'プランの変更・解約は、$whereから行えます。' : '期限が過ぎると、ここから加入できるようになります。'}';
}

/// 契約について、ホームの上に出すお知らせ。
enum ContractNotice {
  doubleBilled('有料プランを2か所で契約していて、両方に請求されています'),
  billingIssue('有料プランの更新のお支払いができませんでした');

  const ContractNotice(this.message);
  final String message;

  static ContractNotice? of(AiStatus? status) {
    if (isDoubleBilled(status)) return doubleBilled;
    if (status?.subscriptions.any((s) => s.billingIssue) ?? false) {
      return billingIssue;
    }
    return null;
  }
}

/// 最後にサーバーから聞いた状態での、契約のお知らせ（アカウントごと）。
///
/// このためだけにサーバーへは聞かない（AI や Googleカレンダー連携が状態を読んだときに入る）。
class ContractNoticeNotifier
    extends Notifier<({String? uid, ContractNotice? notice})> {
  @override
  ({String? uid, ContractNotice? notice}) build() => (uid: null, notice: null);

  void update(String? uid, AiStatus status) =>
      state = (uid: uid, notice: ContractNotice.of(status));
}

final contractNoticeProvider =
    NotifierProvider<
      ContractNoticeNotifier,
      ({String? uid, ContractNotice? notice})
    >(ContractNoticeNotifier.new);
