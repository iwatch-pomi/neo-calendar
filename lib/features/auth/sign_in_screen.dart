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

  /// 入力が足りないときは、送る前に知らせる（空のまま送ると、Firebase から
  /// 英語の「Error」だけが返ってくる）。足りていれば null。
  String? _missingInput({required bool needsPassword}) {
    if (_email.text.trim().isEmpty) return 'メールアドレスを入力してください';
    if (needsPassword && _password.text.isEmpty) return 'パスワードを入力してください';
    return null;
  }

  /// 入力が足りていれば実行する。足りなければエラーを出して false。
  Future<bool> _runWithInput(
    Future<void> Function(AuthService auth) action, {
    required bool needsPassword,
  }) async {
    final missing = _missingInput(needsPassword: needsPassword);
    if (missing != null) {
      setState(() => _error = missing);
      return false;
    }
    await _run(action);
    return _error == null;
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

  // Android では、Apple の画面がブラウザで開く（iPhone で作ったアカウントにも入れるように）
  bool get _showApple =>
      kIsWeb ||
      defaultTargetPlatform == TargetPlatform.iOS ||
      defaultTargetPlatform == TargetPlatform.android ||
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
                  Text.rich(
                    TextSpan(
                      children: [
                        const TextSpan(text: '予定が崩れても、\n'),
                        TextSpan(
                          text: '計画を立て直せる。',
                          style: TextStyle(color: neo.primary),
                        ),
                      ],
                    ),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 26,
                      height: 1.35,
                      fontWeight: FontWeight.w800,
                      color: neo.ink,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'ToDoを予定に変えて、もうタスクを溜めない。\n'
                    '会議はそのままに、ずらせるタスクを自動で調整します。',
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
                      backgroundColor: neo.card,
                      foregroundColor: neo.ink,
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
                        : () => _runWithInput(
                            (a) => _signUp
                                ? a.signUpWithEmail(
                                    _email.text.trim(),
                                    _password.text,
                                  )
                                : a.signInWithEmail(
                                    _email.text.trim(),
                                    _password.text,
                                  ),
                            needsPassword: true,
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
                                  final sent = await _runWithInput(
                                    (a) =>
                                        a.sendPasswordReset(_email.text.trim()),
                                    needsPassword: false,
                                  );
                                  if (sent) {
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
      child: Container(
        width: 76,
        height: 76,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: neo.card,
          border: Border.all(color: neo.line, width: 3),
        ),
        child: Icon(Icons.check_rounded, color: neo.primary, size: 46),
      ),
    );
  }
}
