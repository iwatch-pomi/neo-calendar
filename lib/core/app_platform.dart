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

  /// アプリを配っているストアの名前。
  String get storeName => switch (this) {
    ios => 'App Store',
    android => 'Google Play',
    web => 'App Store / Google Play',
  };

  /// 有料プランの支払い・解約についての注意書き（購入の画面の下に出す）。
  List<String> get billingNotes => switch (this) {
    android => const [
      'お支払いは Google アカウント（Google Play）に請求されます。',
      '期間の終わりまでに解約しない限り、毎月自動で更新されます。',
      '解約は Google Play ストアの「お支払いと定期購入」＞「定期購入」からできます。',
    ],
    _ => const [
      'お支払いは Apple ID に請求されます。',
      '期間の終わる24時間前までに解約しない限り、毎月自動で更新されます。',
      '解約は iPhone の「設定」＞ Apple ID ＞「サブスクリプション」からできます。',
    ],
  };
}
