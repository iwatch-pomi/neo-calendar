import 'package:firebase_core/firebase_core.dart';

/// ビルド時に `--dart-define` で渡す設定（Codemagic の環境変数から渡す）。
///
/// iOS の Firebase 設定は `GoogleService-Info.plist` の値をそのまま使う：
/// - `FIREBASE_API_KEY`             … API_KEY
/// - `FIREBASE_IOS_APP_ID`          … GOOGLE_APP_ID
/// - `FIREBASE_MESSAGING_SENDER_ID` … GCM_SENDER_ID
/// - `FIREBASE_PROJECT_ID`          … PROJECT_ID
/// - `FIREBASE_STORAGE_BUCKET`      … STORAGE_BUCKET
/// - `GOOGLE_IOS_CLIENT_ID`         … CLIENT_ID（Googleでサインイン用）
class Env {
  const Env._();

  static const iosBundleId = 'com.iwatchsan.neocalendar';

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
}
