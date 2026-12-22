import 'package:flutter/services.dart';
import 'package:purchases_flutter/purchases_flutter.dart';

import '../../../core/app_platform.dart';
import 'ai_models.dart';

/// App Store・Google Play で売っているプランの1つ。
class PlanOffer {
  const PlanOffer({required this.plan, required this.priceLabel, this.package});

  final AiPlan plan;

  /// ストアの値段（例：「¥480」）。
  final String priceLabel;

  /// RevenueCat のパッケージ（デモ・テストでは null）。
  final Object? package;
}

class BillingException implements Exception {
  const BillingException(this.message, {this.cancelled = false});
  final String message;

  /// ユーザーが購入の画面を閉じた（エラーとして出さない）。
  final bool cancelled;

  @override
  String toString() => message;
}

/// 有料プランの購入（App Store・Google Play のアプリ内課金）。購入・解約・更新は RevenueCat が管理する。
/// どのプランが有効かは、アプリではなくサーバーが RevenueCat に問い合わせて決める。
abstract class BillingService {
  /// 購入できるプラン（安い順）。
  Future<List<PlanOffer>> offers();

  /// 購入する。成功したら true（閉じたら BillingException(cancelled: true)）。
  Future<void> purchase(PlanOffer offer);

  /// 以前の購入を復元する（機種変更など）。
  Future<void> restore();

  /// この端末で購入できるか（Web 版では購入できない）。
  bool get canPurchase => true;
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
          : 'すでに Google Play（Android）で加入しています。二重に請求されないように、プランの変更は Android のアプリで行うか、先に解約してください',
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

  @override
  bool get canPurchase => true;

  Future<void> _ensureConfigured() async {
    if (apiKey.isEmpty) {
      throw const BillingException('購入の設定がまだ済んでいません');
    }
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
        PurchasesErrorCode.productAlreadyPurchasedError =>
          'すでに購入済みです。「購入を復元」をお試しください',
        _ => '購入できませんでした（${e.message ?? code.name}）',
      });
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

/// Web 版：購入はできない（アプリ内課金はスマホのアプリだけ）。
/// スマホのアプリで加入したプランは、サーバーが同じアカウントで確認するので Web でも使える。
class WebBillingService implements BillingService {
  const WebBillingService();

  @override
  bool get canPurchase => false;

  @override
  Future<List<PlanOffer>> offers() async => [
    for (final p in AiPlan.paid)
      PlanOffer(plan: p, priceLabel: '¥${_yen(p.priceYen)}'),
  ];

  @override
  Future<void> purchase(PlanOffer offer) async =>
      throw const BillingException(webPurchaseMessage);

  /// 購入の復元はできないので、サーバーでプランを読み直すだけにする。
  @override
  Future<void> restore() async {}
}

/// Web 版で有料プランについて伝える文言。
const webPurchaseMessage =
    '有料プランには、iPhone アプリ（App Store）か Android アプリ（Google Play）から加入できます。'
    '加入すると、同じアカウントでサインインした Web 版でも使えます。';

/// デモモード・テスト：購入すると、すぐそのプランになる。
class DemoBillingService implements BillingService {
  DemoBillingService({required this.onPurchased});

  final void Function(AiPlan plan) onPurchased;

  @override
  bool get canPurchase => true;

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
