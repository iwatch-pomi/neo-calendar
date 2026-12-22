import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'core/messenger.dart';
import 'core/theme.dart';
import 'core/responsive.dart';
import 'data/providers.dart';
import 'features/addons/theme/app_theme.dart';
import 'features/auth/sign_in_screen.dart';
import 'features/home_shell.dart';

class NeoCalendarApp extends ConsumerWidget {
  const NeoCalendarApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return MaterialApp(
      scaffoldMessengerKey: rootMessengerKey,
      title: 'ラボカレ',
      debugShowCheckedModeBanner: false,
      // アドオン「着せかえ」の色とデザイン
      theme: buildTheme(ref.watch(neoColorsProvider)),
      locale: const Locale('ja'),
      supportedLocales: const [Locale('ja'), Locale('en')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: const AuthGate(),
    );
  }
}

/// サインイン状態に応じてホームかサインイン画面を出す。
class AuthGate extends ConsumerWidget {
  const AuthGate({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(demoModeProvider)) return const HomeShell();
    final user = ref.watch(currentUserProvider);
    return user.when(
      data: (u) => u == null
          ? const ReadableWidth(maxWidth: 480, child: SignInScreen())
          // ユーザーが変わったらホーム以下の状態を作り直す
          : HomeShell(key: ValueKey(u.uid)),
      loading: () =>
          const Scaffold(body: Center(child: CircularProgressIndicator())),
      error: (e, _) => const Scaffold(
        body: Center(child: Text('サインインの状態を読めませんでした。開き直してください')),
      ),
    );
  }
}
