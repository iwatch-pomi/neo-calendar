import 'package:firebase_core/firebase_core.dart';

import 'app_platform.dart';

/// ビルド時に `--dart-define` で渡す設定（Codemagic の環境変数から渡す）。
///
/// iOS の Firebase 設定は `GoogleService-Info.plist` の値をそのまま使う：
/// - `FIREBASE_API_KEY`             … API_KEY
/// - `FIREBASE_IOS_APP_ID`          … GOOGLE_APP_ID
/// - `FIREBASE_MESSAGING_SENDER_ID` … GCM_SENDER_ID
/// - `FIREBASE_PROJECT_ID`          … PROJECT_ID
/// - `FIREBASE_STORAGE_BUCKET`      … STORAGE_BUCKET
/// - `GOOGLE_IOS_CLIENT_ID`         … CLIENT_ID（Googleでサインイン用）
///
/// Web 版の Firebase 設定（Firebase コンソールで追加した「ウェブアプリ」の値）：
/// - `FIREBASE_WEB_API_KEY`   … apiKey
/// - `FIREBASE_WEB_APP_ID`    … appId
/// - `FIREBASE_AUTH_DOMAIN`   … authDomain（省くと `<FIREBASE_PROJECT_ID>.firebaseapp.com`）
/// - `GOOGLE_WEB_CLIENT_ID`   … Google Cloud の「ウェブ クライアント」の ID（Googleカレンダー連携用）
/// messagingSenderId・projectId・storageBucket は iOS と同じものを使う。
///
/// Android 版の Firebase 設定（Firebase コンソールで追加した「Android アプリ」の値。
/// google-services.json を開くと書いてある）：
/// - `FIREBASE_ANDROID_API_KEY` … client.api_key.current_key
/// - `FIREBASE_ANDROID_APP_ID`  … client.client_info.mobilesdk_app_id
/// - `GOOGLE_WEB_CLIENT_ID`     … Web 版と同じ。Android の Googleでサインインにも使う
/// messagingSenderId・projectId・storageBucket は iOS と同じものを使う。
///
/// AIアシスタント（有料アドオン）：
/// - `REVENUECAT_IOS_API_KEY` … RevenueCat の iOS 用の公開 API キー（appl_ で始まる。秘密の鍵ではない）
/// - `REVENUECAT_ANDROID_API_KEY` … RevenueCat の Android 用の公開 API キー（goog_ で始まる）
/// - `PRIVACY_POLICY_URL`     … プライバシーポリシーの URL。省くとストアの `/privacy.html` を使う
///
/// アドオンストア（Webサイト。store/ を Firebase Hosting に公開したもの）：
/// - `ADDON_STORE_URL` … ストアの URL。省くと `https://<FIREBASE_PROJECT_ID>.web.app` を使う
class Env {
  const Env._();

  static const iosBundleId = 'com.iwatchsan.neocalendar';

  /// Android のパッケージ名（Google Play のアプリの ID）。
  static const androidPackage = 'com.iwatchsan.neocalendar';

  static const firebaseApiKey = String.fromEnvironment('FIREBASE_API_KEY');
  static const firebaseIosAppId = String.fromEnvironment('FIREBASE_IOS_APP_ID');
  static const firebaseMessagingSenderId = String.fromEnvironment(
    'FIREBASE_MESSAGING_SENDER_ID',
  );
  static const firebaseProjectId = String.fromEnvironment(
    'FIREBASE_PROJECT_ID',
  );
  static const firebaseStorageBucket = String.fromEnvironment(
    'FIREBASE_STORAGE_BUCKET',
  );
  static const googleIosClientId = String.fromEnvironment(
    'GOOGLE_IOS_CLIENT_ID',
  );

  static const firebaseWebApiKey = String.fromEnvironment(
    'FIREBASE_WEB_API_KEY',
  );
  static const firebaseWebAppId = String.fromEnvironment('FIREBASE_WEB_APP_ID');
  static const _firebaseAuthDomain = String.fromEnvironment(
    'FIREBASE_AUTH_DOMAIN',
  );
  static const googleWebClientId = String.fromEnvironment(
    'GOOGLE_WEB_CLIENT_ID',
  );

  static const firebaseAndroidApiKey = String.fromEnvironment(
    'FIREBASE_ANDROID_API_KEY',
  );
  static const firebaseAndroidAppId = String.fromEnvironment(
    'FIREBASE_ANDROID_APP_ID',
  );

  static const revenueCatIosApiKey = String.fromEnvironment(
    'REVENUECAT_IOS_API_KEY',
  );
  static const revenueCatAndroidApiKey = String.fromEnvironment(
    'REVENUECAT_ANDROID_API_KEY',
  );
  static const _privacyPolicyUrl = String.fromEnvironment('PRIVACY_POLICY_URL');

  static const _addonStoreUrl = String.fromEnvironment('ADDON_STORE_URL');

  /// アドオンストアの URL（末尾の / なし）。分からなければ空。
  static String get addonStoreUrl {
    final url = _addonStoreUrl.isNotEmpty
        ? _addonStoreUrl
        : firebaseProjectId.isNotEmpty
        ? 'https://$firebaseProjectId.web.app'
        : '';
    return url.endsWith('/') ? url.substring(0, url.length - 1) : url;
  }

  /// プライバシーポリシーの URL。指定がなければ、アドオンストアに載せたもの
  /// （docs/privacy-policy.md から作る `privacy.html`）。
  static String get privacyPolicyUrl => _privacyPolicyUrl.isNotEmpty
      ? _privacyPolicyUrl
      : addonStoreUrl.isNotEmpty
      ? '$addonStoreUrl/privacy.html'
      : '';

  /// Apple の標準の使用許諾契約（EULA）。iPhone 版の利用規約。
  static const appleEulaUrl =
      'https://www.apple.com/legal/internet-services/itunes/dev/stdeula/';

  /// 利用規約。iPhone 版は Apple の標準の使用許諾契約、
  /// Android 版・Web 版はアドオンストアに載せたもの（docs/terms.md から作る `terms.html`）。
  static String get termsUrl => AppPlatform.current == AppPlatform.ios
      ? appleEulaUrl
      : addonStoreUrl.isNotEmpty
      ? '$addonStoreUrl/terms.html'
      : appleEulaUrl;

  /// 特定商取引法に基づく表記（Web 版で有料プランを売るときに要る。docs/tokushoho.md から作る）。
  static String get legalNoticeUrl =>
      addonStoreUrl.isNotEmpty ? '$addonStoreUrl/tokushoho.html' : '';

  /// サブスクリプションの管理画面（解約・お支払い）。
  static String get manageSubscriptionsUrl =>
      AppPlatform.current == AppPlatform.android
      ? 'https://play.google.com/store/account/subscriptions?package=$androidPackage'
      : 'https://apps.apple.com/account/subscriptions';

  /// Android 用の Firebase 設定。渡されていなければ null（デモモードで起動する）。
  static FirebaseOptions? get androidFirebaseOptions {
    if (firebaseAndroidApiKey.isEmpty ||
        firebaseAndroidAppId.isEmpty ||
        firebaseProjectId.isEmpty) {
      return null;
    }
    return FirebaseOptions(
      apiKey: firebaseAndroidApiKey,
      appId: firebaseAndroidAppId,
      messagingSenderId: firebaseMessagingSenderId,
      projectId: firebaseProjectId,
      storageBucket: firebaseStorageBucket.isEmpty
          ? null
          : firebaseStorageBucket,
    );
  }

  /// iOS 用の Firebase 設定。渡されていなければ null（端末内の設定ファイルを使う）。
  static FirebaseOptions? get iosFirebaseOptions {
    if (firebaseApiKey.isEmpty || firebaseIosAppId.isEmpty) return null;
    return FirebaseOptions(
      apiKey: firebaseApiKey,
      appId: firebaseIosAppId,
      messagingSenderId: firebaseMessagingSenderId,
      projectId: firebaseProjectId,
      storageBucket: firebaseStorageBucket.isEmpty
          ? null
          : firebaseStorageBucket,
      iosBundleId: iosBundleId,
      iosClientId: googleIosClientId.isEmpty ? null : googleIosClientId,
    );
  }

  /// Web 版の Firebase 設定。渡されていなければ null（デモモードで起動する）。
  static FirebaseOptions? get webFirebaseOptions {
    if (firebaseWebApiKey.isEmpty ||
        firebaseWebAppId.isEmpty ||
        firebaseProjectId.isEmpty) {
      return null;
    }
    return FirebaseOptions(
      apiKey: firebaseWebApiKey,
      appId: firebaseWebAppId,
      messagingSenderId: firebaseMessagingSenderId,
      projectId: firebaseProjectId,
      authDomain: _firebaseAuthDomain.isNotEmpty
          ? _firebaseAuthDomain
          : '$firebaseProjectId.firebaseapp.com',
      storageBucket: firebaseStorageBucket.isEmpty
          ? null
          : firebaseStorageBucket,
    );
  }
}
