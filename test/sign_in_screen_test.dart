import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:neo_calendar/core/theme.dart';
import 'package:neo_calendar/data/providers.dart';
import 'package:neo_calendar/features/auth/auth_service.dart';
import 'package:neo_calendar/features/auth/sign_in_screen.dart';

/// 呼ばれたものを記録するだけの認証。
class _RecordingAuth extends DemoAuthService {
  final calls = <String>[];
  @override
  Future<void> sendPasswordReset(String email) async =>
      calls.add('reset:$email');
  @override
  Future<void> signInWithEmail(String email, String password) async =>
      calls.add('signIn:$email');
}

void main() {
  Future<_RecordingAuth> pump(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1179, 2556);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final auth = _RecordingAuth();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [authServiceProvider.overrideWithValue(auth)],
        child: MaterialApp(theme: buildTheme(), home: const SignInScreen()),
      ),
    );
    await tester.pumpAndSettle();
    return auth;
  }

  Finder field(String label) => find.widgetWithText(TextField, label);

  testWidgets('メールアドレスが空のまま「パスワードを忘れた」を押すと、入力をお願いする', (tester) async {
    final auth = await pump(tester);
    await tester.tap(find.text('パスワードを忘れた'));
    await tester.pumpAndSettle();
    expect(find.text('メールアドレスを入力してください'), findsOneWidget);
    expect(find.text('パスワード再設定メールを送りました'), findsNothing);
    expect(auth.calls, isEmpty);

    // 入力してから押せば送れて、エラーは消える
    await tester.enterText(field('メールアドレス'), ' lab@example.com ');
    await tester.tap(find.text('パスワードを忘れた'));
    await tester.pumpAndSettle();
    expect(auth.calls, ['reset:lab@example.com']);
    expect(find.text('メールアドレスを入力してください'), findsNothing);
    expect(find.text('パスワード再設定メールを送りました'), findsOneWidget);
  });

  testWidgets('空のままサインインを押しても、送らずに足りないものを伝える', (tester) async {
    final auth = await pump(tester);
    await tester.tap(find.widgetWithText(FilledButton, 'サインイン'));
    await tester.pumpAndSettle();
    expect(find.text('メールアドレスを入力してください'), findsOneWidget);

    await tester.enterText(field('メールアドレス'), 'lab@example.com');
    await tester.tap(find.widgetWithText(FilledButton, 'サインイン'));
    await tester.pumpAndSettle();
    expect(find.text('パスワードを入力してください'), findsOneWidget);
    expect(auth.calls, isEmpty);
  });

  test('知らないエラーでも、英語の「Error」だけを出さない', () {
    final message = authErrorMessage(
      FirebaseAuthException(code: 'something-new', message: 'Error'),
    );
    expect(message, isNot('Error'));
    expect(message, contains('もう一度お試しください'));
    expect(
      authErrorMessage(FirebaseAuthException(code: 'missing-email')),
      'メールアドレスを入力してください',
    );
  });
}
