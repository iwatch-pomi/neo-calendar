import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';

import 'env.dart';

Future<void>? _initFuture;

/// GoogleSignIn は1回だけ初期化する必要があるため、サインインと
/// Googleカレンダー連携の両方からこの関数を使う。
Future<void> ensureGoogleSignInInitialized() {
  return _initFuture ??= GoogleSignIn.instance.initialize(
    // iOS・Web ではビルド時に渡した Google のクライアントIDを使う
    clientId: kIsWeb
        ? (Env.googleWebClientId.isEmpty ? null : Env.googleWebClientId)
        : defaultTargetPlatform == TargetPlatform.iOS &&
              Env.googleIosClientId.isNotEmpty
        ? Env.googleIosClientId
        : null,
  );
}
