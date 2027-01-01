import 'package:flutter/services.dart';
import 'package:purchases_flutter/purchases_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/app_platform.dart';
import '../../../core/env.dart';
import '../../../core/page_url/page_url.dart';
import 'ai_models.dart';
import 'ai_service.dart';

/// 売っているプランの1つ。
class PlanOffer {
  const PlanOffer({required this.plan, required this.priceLabel, this.package});

  final AiPlan plan;

  /// 値段（例：「¥480」）。iPhone では App Store の表示を使う。
  final String priceLabel;

  /// RevenueCat のパッケージ（デモ・テストでは null）。
  final Object? package;
}

class BillingException implements Exception {
  const BillingException(
    this.message, {
    this.cancelled = false,
    this.otherAccount = false,
  });
  final String message;

  /// ユーザーが購入の画面を閉じた（エラーとして出さない）。
  final bool cancelled;

  /// この端末の購入が、ラボカレの別のアカウントで使われている（長い説明なので、ダイアログで出す）。
  final bool otherAccount;

  @override
  String toString() => message;
}

/// 有料プランの購入（iPhone は App Store のアプリ内課金、Web 版は Stripe）。
/// どのプランが有効かは、アプリではなくサーバーが両方に問い合わせて決める。
abstract class BillingService {
  /// 購入できるプラン（安い順）。
  Future<List<PlanOffer>> offers();

  /// 購入する。成功したら true（閉じたら BillingException(cancelled: true)）。
  Future<void> purchase(PlanOffer offer);

  /// 以前の購入を復元する（機種変更など）。
  Future<void> restore();

  /// ここで買うと、どこの契約になるか。
  PlanStore get store;

  /// ここで購入できるか。Web 版は、サーバーが申し込みを始めているときだけ。
  bool canPurchase(AiStatus? status) => true;

  /// 契約の管理（解約・支払い方法の変更）の画面の URL。
  Future<String> manageUrl();
}

/// 購入が、ラボカレの別のアカウントに付いているときの説明。
const otherAccountMessage =
    'この端末のストアのアカウントで加入した有料プランは、ラボカレの別のアカウントで使われています。\n\n'
    '加入したときのアカウントでサインインし直すと、そのまま使えます。'
    '「Appleでサインイン」「Googleでサインイン」「メールアドレス」は、別々のアカウントになることがあります。';

/// この端末で最後に有料プランに加入した、ラボカレのアカウント（端末の中だけに保存する）。
///
/// ストアの購入は Apple ID・Google アカウントに1つなので、同じ端末で別のラボカレのアカウントに
/// 切り替えて購入・復元すると、混乱や二重の加入のもとになる。その前に知らせるために覚えておく。
class PurchaseOwner {
  const PurchaseOwner({required this.uid, required this.label});
  final String uid;

  /// 画面に出す名前（メールアドレスの一部を伏せたもの）。
  final String label;

  static const _uidKey = 'billing.ownerUid';
  static const _labelKey = 'billing.ownerLabel';

  static PurchaseOwner? read(SharedPreferences? prefs) {
    final uid = prefs?.getString(_uidKey);
    if (uid == null || uid.isEmpty) return null;
    return PurchaseOwner(uid: uid, label: prefs?.getString(_labelKey) ?? '');
  }

  static Future<void> save(
    SharedPreferences? prefs, {
    required String uid,
    String? email,
  }) async {
    await prefs?.setString(_uidKey, uid);
    await prefs?.setString(_labelKey, maskEmail(email));
  }

  /// [uid] のものなら忘れる（加入が終わった・アカウントを消した）。
  static Future<void> forget(SharedPreferences? prefs, String uid) async {
    if (read(prefs)?.uid != uid) return;
    await prefs?.remove(_uidKey);
    await prefs?.remove(_labelKey);
  }
}

/// 「taro@example.com」→「ta***@example.com」。
String maskEmail(String? email) {
  final at = email?.lastIndexOf('@') ?? -1;
  if (email == null || at <= 0) return '';
  final keep = at <= 2 ? 1 : 2;
  return '${email.substring(0, keep)}***${email.substring(at)}';
}

/// RevenueCat のパッケージから、プランを決める。
/// パッケージの ID か、商品 ID の区切り（_ や .）の中に mini / plus を入れておく。
AiPlan? planForIds(String packageId, String productId) {
  for (final id in [packageId, productId]) {
    final parts = id.toLowerCase().split(RegExp(r'[._\-:]'));
    for (final p in AiPlan.paid) {
      if (parts.contains(p.name)) return p;
    }
  }
  return null;
}

/// 今ある定期購入の1つ（[planChangeFor] で使うところだけ）。
typedef ActiveSubscription = ({String productId, Store store, bool willRenew});

/// プランを買うときに、今の定期購入から「切り替える」ための指定を決める。
///
/// Google Play は、別の商品をそのまま買うと、前の定期購入も続いて**二重に請求される**。
/// 前の商品を渡して切り替える（App Store は、同じグループの中なら自動で切り替わる）。
/// - 上のプランへ：すぐに切り替え、残りの期間の差額だけを払う
/// - 下のプランへ：次の更新日に切り替える（それまでは今のプランを使える）
///
/// もう一方のストアで加入しているときは切り替えられないので、[BillingException] で断る。
StoreProductChangeInfo? planChangeFor({
  required AiPlan plan,
  required String productId,
  required List<ActiveSubscription> active,
  required bool android,
}) {
  final here = android ? Store.playStore : Store.appStore;
  final other = android ? Store.appStore : Store.playStore;
  if (active.any((s) => s.store == other && s.willRenew)) {
    throw BillingException(
      android
          ? 'すでに App Store（iPhone）で加入しています。二重に請求されないように、プランの変更は iPhone のアプリで行うか、先に解約してください'
          : 'すでに別のストアで加入しています。二重に請求されないように、プランの変更は加入したときの端末で行うか、先に解約してください',
    );
  }
  if (!android) return null;
  // Google Play の商品 ID には「:基本プラン」が付くことがある
  String base(String id) => id.split(':').first;
  for (final s in active) {
    if (s.store != here || base(s.productId) == base(productId)) continue;
    final from = planForIds('', base(s.productId));
    if (from == null) continue;
    return StoreProductChangeInfo(
      base(s.productId),
      replacementMode: plan.index > from.index
          ? StoreReplacementMode.chargeProratedPrice
          : StoreReplacementMode.deferred,
    );
  }
  return null;
}

/// 本番：RevenueCat。アプリのユーザー ID には Firebase の uid を使う（サーバーがその ID で問い合わせる）。
class RevenueCatBillingService implements BillingService {
  RevenueCatBillingService({required this.apiKey, required this.uid});

  final String apiKey;
  final String uid;
  static String? _configuredFor;

  static const _usedByOther = {
    PurchasesErrorCode.receiptAlreadyInUseError,
    PurchasesErrorCode.receiptInUseByOtherSubscriberError,
    PurchasesErrorCode.purchaseBelongsToOtherUser,
  };

  @override
  PlanStore get store => AppPlatform.current == AppPlatform.android
      ? PlanStore.playStore
      : PlanStore.appStore;

  @override
  bool canPurchase(AiStatus? status) => true;

  @override
  Future<String> manageUrl() async => Env.manageSubscriptionsUrl;

  Future<void> _ensureConfigured() async {
    if (apiKey.isEmpty) {
      throw const BillingException('購入の設定がまだ済んでいません');
    }
    // だれの購入か決まらないまま買うと、アカウントに付かない購入になってしまう
    if (uid.isEmpty) throw const BillingException('サインインし直してください');
    if (_configuredFor == uid) return;
    if (await Purchases.isConfigured) {
      await Purchases.logIn(uid);
    } else {
      await Purchases.configure(
        PurchasesConfiguration(apiKey)..appUserID = uid,
      );
    }
    _configuredFor = uid;
  }

  Future<T> _guard<T>(Future<T> Function() fn) async {
    try {
      await _ensureConfigured();
      return await fn();
    } on PlatformException catch (e) {
      final code = PurchasesErrorHelper.getErrorCode(e);
      if (code == PurchasesErrorCode.purchaseCancelledError) {
        throw const BillingException('購入を取り消しました', cancelled: true);
      }
      throw BillingException(switch (code) {
        PurchasesErrorCode.networkError => '通信できませんでした。もう一度お試しください',
        PurchasesErrorCode.purchaseNotAllowedError =>
          'この端末では購入できません（スクリーンタイムなどの設定をご確認ください）',
        PurchasesErrorCode.paymentPendingError => '支払いの承認待ちです。承認されると使えるようになります',
        PurchasesErrorCode.receiptAlreadyInUseError ||
        PurchasesErrorCode.receiptInUseByOtherSubscriberError ||
        PurchasesErrorCode.purchaseBelongsToOtherUser => otherAccountMessage,
        PurchasesErrorCode.productAlreadyPurchasedError =>
          'すでに購入済みです。「購入を復元」をお試しください',
        _ => '購入できませんでした（${e.message ?? code.name}）',
      }, otherAccount: _usedByOther.contains(code));
    }
  }

  @override
  Future<List<PlanOffer>> offers() => _guard(() async {
    final offerings = await Purchases.getOfferings();
    final packages = offerings.current?.availablePackages ?? const <Package>[];
    final list = <PlanOffer>[
      for (final p in packages)
        if (planForIds(p.identifier, p.storeProduct.identifier)
            case final plan?)
          PlanOffer(
            plan: plan,
            priceLabel: p.storeProduct.priceString,
            package: p,
          ),
    ]..sort((a, b) => a.plan.index.compareTo(b.plan.index));
    return list;
  });

  @override
  Future<void> purchase(PlanOffer offer) => _guard(() async {
    final package = offer.package;
    if (package is! Package) {
      throw const BillingException('このプランは今は購入できません');
    }
    final info = await Purchases.getCustomerInfo();
    final change = planChangeFor(
      plan: offer.plan,
      productId: package.storeProduct.identifier,
      active: [
        for (final s in info.subscriptionsByProductIdentifier.values)
          if (s.isActive)
            (
              productId: s.productIdentifier,
              store: s.store,
              willRenew: s.willRenew,
            ),
      ],
      android: AppPlatform.current == AppPlatform.android,
    );
    await Purchases.purchase(
      PurchaseParams.package(package, productChangeInfo: change),
    );
  });

  @override
  Future<void> restore() => _guard(() async {
    await Purchases.restorePurchases();
  });
}

/// Web 版：Stripe の画面（checkout.stripe.com）で申し込む。カード番号はラボカレを通らない。
/// 購入のあとは「?purchase=done」を付けて戻ってくる（web_purchase_return.dart）。
class WebBillingService implements BillingService {
  const WebBillingService({
    required this.ai,
    this.origin = _pageOrigin,
    this.open = openPage,
  });

  final AiService ai;
  final String Function() origin;

  /// 同じタブで、Stripe の画面へ移る。
  final void Function(String url) open;

  static String _pageOrigin() => Uri.base.origin;

  @override
  PlanStore get store => PlanStore.web;

  @override
  bool canPurchase(AiStatus? status) => status?.webPurchase ?? false;

  @override
  Future<List<PlanOffer>> offers() async => [
    for (final p in AiPlan.paid)
      PlanOffer(plan: p, priceLabel: '¥${_yen(p.priceYen)}'),
  ];

  @override
  Future<void> purchase(PlanOffer offer) async =>
      open(await ai.webCheckoutUrl(offer.plan, origin: origin()));

  /// 購入の復元はいらないので、サーバーでプランを読み直すだけにする。
  @override
  Future<void> restore() async {}

  @override
  Future<String> manageUrl() => ai.webPortalUrl(origin: origin());
}

/// Web 版で申し込みを始めていないあいだの文言。
///
/// iPhone 版には、ほかの OS の名前を入れない（App Store の審査 Guideline 2.3.10）。
const webPurchaseMessage =
    '有料プランには、iPhone アプリ（App Store）から加入できます。'
    'Web 版での申し込みは準備中です。'
    '加入すると、同じアカウントでサインインした Web 版でも使えます。';

/// デモモード・テスト：購入すると、すぐそのプランになる。
class DemoBillingService implements BillingService {
  DemoBillingService({required this.onPurchased, PlanStore? store})
    : store =
          store ??
          switch (AppPlatform.current) {
            AppPlatform.android => PlanStore.playStore,
            AppPlatform.web => PlanStore.web,
            AppPlatform.ios => PlanStore.appStore,
          };

  final void Function(AiPlan plan) onPurchased;

  @override
  final PlanStore store;

  @override
  bool canPurchase(AiStatus? status) => true;

  @override
  Future<String> manageUrl() async => Env.manageSubscriptionsUrl;

  @override
  Future<List<PlanOffer>> offers() async => [
    for (final p in AiPlan.paid)
      PlanOffer(plan: p, priceLabel: '¥${_yen(p.priceYen)}'),
  ];

  @override
  Future<void> purchase(PlanOffer offer) async => onPurchased(offer.plan);

  @override
  Future<void> restore() async {}
}

String _yen(int v) => v.toString().replaceAllMapped(
  RegExp(r'(\d)(?=(\d{3})+$)'),
  (m) => '${m[1]},',
);
