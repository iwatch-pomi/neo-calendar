import 'package:flutter/foundation.dart';

/// アプリが動いている場所。ストア（App Store / Google Play）の違いで
/// 文言・購入・利用規約などを変えるときに使う。
enum AppPlatform {
  ios,
  android,
  web;

  /// 今の端末。テストでは debugDefaultTargetPlatformOverride で変えられる。
  static AppPlatform get current {
    if (kIsWeb) return web;
    return defaultTargetPlatform == TargetPlatform.android ? android : ios;
  }

  /// 有料プランを売っている場所の名前。
  String get storeName => switch (this) {
    ios => 'App Store',
    android => 'Google Play',
    web => 'Web',
  };

  /// 有料プランの支払い・解約についての注意書き（購入の画面の下に出す）。
  List<String> get billingNotes => switch (this) {
    android => const [
      'お支払いは Google アカウント（Google Play）に請求されます。',
      '期間の終わりまでに解約しない限り、毎月自動で更新されます。',
      '解約は Google Play ストアの「お支払いと定期購入」＞「定期購入」からできます。',
    ],
    web => const [
      'お支払いは、クレジットカード・デビットカードです。カード番号は決済会社（Stripe）の画面で入力し、ラボカレは受け取りません。',
      '1か月ごとに自動で更新され、同じ金額が請求されます。',
      '解約は、この画面の「契約を管理」からいつでもできます。解約しても、支払い済みの期間の終わりまで使えます。',
    ],
    ios => const [
      'お支払いは Apple ID に請求されます。',
      '期間の終わる24時間前までに解約しない限り、毎月自動で更新されます。',
      '解約は iPhone の「設定」＞ Apple ID ＞「サブスクリプション」からできます。',
    ],
  };
}
