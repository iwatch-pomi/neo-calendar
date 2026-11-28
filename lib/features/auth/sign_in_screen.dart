import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme.dart';
import '../../data/providers.dart';
import 'auth_service.dart';

class SignInScreen extends ConsumerStatefulWidget {
  const SignInScreen({super.key});

  @override
  ConsumerState<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends ConsumerState<SignInScreen> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _signUp = false;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function(AuthService auth) action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action(ref.read(authServiceProvider));
    } catch (e) {
      if (mounted) setState(() => _error = authErrorMessage(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  bool get _showApple =>
      kIsWeb ||
      defaultTargetPlatform == TargetPlatform.iOS ||
      defaultTargetPlatform == TargetPlatform.macOS;

  @override
  Widget build(BuildContext context) {
    final neo = context.neo;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const _Logo(),
                  const SizedBox(height: 12),
                  Text(
                    'ToDoを、予定にする。',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                      color: neo.ink,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '予定に入っていないToDoは溜まるだけ。\n'
                    'NeoCalendarは、ToDoを時間に置いて確実に消化します。',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: neo.subtle, height: 1.5),
                  ),
                  const SizedBox(height: 32),
                  if (_showApple) ...[
                    FilledButton.icon(
                      onPressed: _busy
                          ? null
                          : () => _run((a) => a.signInWithApple()),
                      style: FilledButton.styleFrom(
                        backgroundColor: Colors.black,
                        foregroundColor: Colors.white,
                        minimumSize: const Size.fromHeight(50),
                      ),
                      icon: const Icon(Icons.apple, size: 22),
                      label: const Text('Appleでサインイン'),
                    ),
                    const SizedBox(height: 12),
                  ],
                  OutlinedButton.icon(
                    onPressed: _busy
                        ? null
                        : () => _run((a) => a.signInWithGoogle()),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(50),
                    ),
                    icon: const Text(
                      'G',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 18,
                        color: Color(0xFF4285F4),
                      ),
                    ),
                    label: const Text('Googleでサインイン'),
                  ),
                  const SizedBox(height: 24),
                  Row(
                    children: [
                      const Expanded(child: Divider()),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        child: Text(
                          'またはメールで',
                          style: TextStyle(color: neo.subtle),
                        ),
                      ),
                      const Expanded(child: Divider()),
                    ],
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: _email,
                    keyboardType: TextInputType.emailAddress,
                    autofillHints: const [AutofillHints.email],
                    decoration: const InputDecoration(labelText: 'メールアドレス'),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _password,
                    obscureText: true,
                    autofillHints: [
                      _signUp
                          ? AutofillHints.newPassword
                          : AutofillHints.password,
                    ],
                    decoration: const InputDecoration(labelText: 'パスワード'),
                  ),
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: _busy
                        ? null
                        : () => _run(
                            (a) => _signUp
                                ? a.signUpWithEmail(
                                    _email.text.trim(),
                                    _password.text,
                                  )
                                : a.signInWithEmail(
                                    _email.text.trim(),
                                    _password.text,
                                  ),
                          ),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(48),
                    ),
                    child: Text(_signUp ? 'アカウントを作成' : 'サインイン'),
                  ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      TextButton(
                        onPressed: () => setState(() => _signUp = !_signUp),
                        child: Text(_signUp ? 'アカウントをお持ちの方' : '新規登録'),
                      ),
                      if (!_signUp)
                        TextButton(
                          onPressed: _busy
                              ? null
                              : () async {
                                  final messenger = ScaffoldMessenger.of(
                                    context,
                                  );
                                  await _run(
                                    (a) =>
                                        a.sendPasswordReset(_email.text.trim()),
                                  );
                                  if (_error == null) {
                                    messenger.showSnackBar(
                                      const SnackBar(
                                        content: Text('パスワード再設定メールを送りました'),
                                      ),
                                    );
                                  }
                                },
                          child: const Text('パスワードを忘れた'),
                        ),
                    ],
                  ),
                  if (_busy)
                    const Padding(
                      padding: EdgeInsets.only(top: 12),
                      child: Center(child: CircularProgressIndicator()),
                    ),
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Text(
                        _error!,
                        textAlign: TextAlign.center,
                        style: TextStyle(color: neo.fixed),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Logo extends StatelessWidget {
  const _Logo();

  @override
  Widget build(BuildContext context) {
    final neo = context.neo;
    return Center(
      child: SizedBox(
        width: 72,
        height: 72,
        child: Stack(
          children: [
            Positioned(
              left: 0,
              top: 0,
              child: Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: neo.fixedFill,
                  border: Border.all(color: neo.fixed, width: 3),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(Icons.lock_rounded, color: neo.fixed, size: 20),
              ),
            ),
            Positioned(
              right: 0,
              bottom: 0,
              child: Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: neo.flexPalette.first,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(Icons.waves_rounded, color: Colors.white),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
