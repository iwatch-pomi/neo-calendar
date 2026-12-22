import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';

import '../../core/google_sign_in_init.dart';

class AppUser {
  const AppUser({required this.uid, this.displayName, this.email});
  final String uid;
  final String? displayName;
  final String? email;
}

/// 認証の抽象。Firebase実装とデモ用実装がある。
abstract class AuthService {
  Stream<AppUser?> authStateChanges();
  Future<void> signInWithApple();
  Future<void> signInWithGoogle();
  Future<void> signInWithEmail(String email, String password);
  Future<void> signUpWithEmail(String email, String password);
  Future<void> sendPasswordReset(String email);
  Future<void> signOut();

  /// 今のユーザーがパスワードでサインインしているか（削除時にパスワードを聞くため）。
  bool get usesPassword;

  /// アカウントを削除する。
  ///
  /// 本人確認をやり直したあと [deleteData] でクラウドのデータを消し、
  /// 最後に認証のアカウントを消す。Appleでサインインしている場合は、
  /// Appleのガイドラインに沿ってトークンも取り消す。
  Future<void> deleteAccount({
    required Future<void> Function() deleteData,
    String? password,
  });
}

/// Firebase Authentication を使った実装（Apple / Google / メール）。
class FirebaseAuthService implements AuthService {
  FirebaseAuthService({FirebaseAuth? auth})
    : _auth = auth ?? FirebaseAuth.instance;

  final FirebaseAuth _auth;

  @override
  Stream<AppUser?> authStateChanges() => _auth.authStateChanges().map(
    (u) => u == null
        ? null
        : AppUser(uid: u.uid, displayName: u.displayName, email: u.email),
  );

  @override
  Future<void> signInWithApple() async {
    final provider = AppleAuthProvider()
      ..addScope('email')
      ..addScope('name');
    if (kIsWeb) {
      await _auth.signInWithPopup(provider);
    } else {
      // iOS ではネイティブの「Appleでサインイン」シート、
      // Android ではブラウザで Apple の画面が開く（Firebase の Apple の設定にある Services ID を使う）。
      await _auth.signInWithProvider(provider);
    }
  }

  @override
  Future<void> signInWithGoogle() async {
    if (kIsWeb) {
      await _auth.signInWithPopup(GoogleAuthProvider());
      return;
    }
    final google = GoogleSignIn.instance;
    await ensureGoogleSignInInitialized();
    final account = await google.authenticate();
    final idToken = account.authentication.idToken;
    if (idToken == null) {
      throw FirebaseAuthException(
        code: 'missing-id-token',
        message: 'GoogleのIDトークンを取得できませんでした',
      );
    }
    await _auth.signInWithCredential(
      GoogleAuthProvider.credential(idToken: idToken),
    );
  }

  @override
  Future<void> signInWithEmail(String email, String password) =>
      _auth.signInWithEmailAndPassword(email: email, password: password);

  @override
  Future<void> signUpWithEmail(String email, String password) =>
      _auth.createUserWithEmailAndPassword(email: email, password: password);

  @override
  Future<void> sendPasswordReset(String email) =>
      _auth.sendPasswordResetEmail(email: email);

  Set<String> get _providers =>
      _auth.currentUser?.providerData.map((p) => p.providerId).toSet() ??
      const {};

  @override
  bool get usesPassword =>
      _providers.contains('password') &&
      !_providers.contains('apple.com') &&
      !_providers.contains('google.com');

  @override
  Future<void> deleteAccount({
    required Future<void> Function() deleteData,
    String? password,
  }) async {
    final user = _auth.currentUser;
    if (user == null) return;
    final providers = _providers;

    // 削除の前に本人確認をやり直す（Firebaseは直近のサインインを求めるため）
    if (providers.contains('apple.com')) {
      final provider = AppleAuthProvider();
      if (kIsWeb) {
        await user.reauthenticateWithPopup(provider);
      } else {
        final cred = await user.reauthenticateWithProvider(provider);
        final code = cred.additionalUserInfo?.authorizationCode;
        if (code != null) {
          // Appleとの連携を解除する。Firebase の Apple プロバイダに
          // 「OAuth コードフロー」の設定（Team ID・Key ID・秘密鍵）が必要。
          // 設定漏れなどで失敗しても、アカウント削除そのものは続ける。
          try {
            await _auth.revokeTokenWithAuthorizationCode(code);
          } catch (e) {
            debugPrint('Appleのトークン取り消しに失敗しました: $e');
          }
        }
      }
    } else if (providers.contains('google.com')) {
      if (kIsWeb) {
        await user.reauthenticateWithPopup(GoogleAuthProvider());
      } else {
        final google = GoogleSignIn.instance;
        await ensureGoogleSignInInitialized();
        final account = await google.authenticate();
        final idToken = account.authentication.idToken;
        await user.reauthenticateWithCredential(
          GoogleAuthProvider.credential(idToken: idToken),
        );
      }
    } else if (providers.contains('password')) {
      if (password == null || password.isEmpty) {
        throw FirebaseAuthException(
          code: 'missing-password',
          message: 'パスワードを入力してください',
        );
      }
      await user.reauthenticateWithCredential(
        EmailAuthProvider.credential(email: user.email!, password: password),
      );
    }

    await deleteData();
    await user.delete();
    if (!kIsWeb && providers.contains('google.com')) {
      try {
        await GoogleSignIn.instance.signOut();
      } catch (_) {}
    }
  }

  @override
  Future<void> signOut() async {
    if (!kIsWeb) {
      try {
        await GoogleSignIn.instance.signOut();
      } catch (_) {
        // Googleでサインインしていない場合は無視
      }
    }
    await _auth.signOut();
  }
}

/// Firebase未設定時のデモ用。常に「デモユーザー」でサインイン済み。
class DemoAuthService implements AuthService {
  static const demoUser = AppUser(uid: 'demo', displayName: 'デモユーザー');

  @override
  Stream<AppUser?> authStateChanges() => Stream.value(demoUser);
  @override
  Future<void> signInWithApple() async {}
  @override
  Future<void> signInWithGoogle() async {}
  @override
  Future<void> signInWithEmail(String email, String password) async {}
  @override
  Future<void> signUpWithEmail(String email, String password) async {}
  @override
  Future<void> sendPasswordReset(String email) async {}
  @override
  Future<void> signOut() async {}

  @override
  bool get usesPassword => false;

  @override
  Future<void> deleteAccount({
    required Future<void> Function() deleteData,
    String? password,
  }) => deleteData();
}

/// Firebase Auth のエラーを日本語メッセージにする。
String authErrorMessage(Object e) {
  if (e is GoogleSignInException) {
    return e.code == GoogleSignInExceptionCode.canceled
        ? 'サインインがキャンセルされました'
        : 'Googleサインインに失敗しました（${e.code.name}）';
  }
  if (e is FirebaseAuthException) {
    switch (e.code) {
      case 'invalid-email':
        return 'メールアドレスの形式が正しくありません';
      case 'user-disabled':
        return 'このアカウントは無効化されています';
      case 'user-not-found':
      case 'wrong-password':
      case 'invalid-credential':
        return 'メールアドレスまたはパスワードが違います';
      case 'email-already-in-use':
        return 'このメールアドレスは既に登録されています';
      case 'weak-password':
        return 'パスワードは6文字以上にしてください';
      case 'user-mismatch':
        return '今サインインしているアカウントとは別のアカウントです。同じアカウントを選んでください';
      case 'requires-recent-login':
        return 'もう一度サインインしてから、やり直してください';
      case 'missing-password':
        return 'パスワードを入力してください';
      case 'missing-email':
        return 'メールアドレスを入力してください';
      case 'too-many-requests':
        return '試した回数が多すぎます。しばらくしてから、もう一度お試しください';
      case 'network-request-failed':
        return 'ネットワークに接続できません';
      case 'canceled':
      case 'web-context-canceled':
      case 'popup-closed-by-user':
        return 'サインインがキャンセルされました';
      default:
        // Firebase のメッセージは英語（「Error」だけのことも）なので出さない
        return 'うまくいきませんでした。もう一度お試しください（${e.code}）';
    }
  }
  debugPrint('うまくいきませんでした: $e');
  return 'うまくいきませんでした。通信を確かめて、もう一度お試しください';
}
