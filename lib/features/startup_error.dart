import 'package:material_ui/material_ui.dart';

/// サーバー（Firebase）につなぐ準備ができず、始められなかったときの画面
/// （iPhone・Android。Web は page_url_web.dart の showStartupErrorPage）。
class StartupErrorApp extends StatelessWidget {
  const StartupErrorApp({super.key, required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'ラボカレ',
    debugShowCheckedModeBanner: false,
    locale: const Locale('ja'),
    supportedLocales: const [Locale('ja'), Locale('en')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    theme: ThemeData(colorSchemeSeed: const Color(0xFF1A73E8)),
    home: Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(32),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 380),
              child: Column(
                children: [
                  const Icon(
                    Icons.cloud_off_rounded,
                    size: 48,
                    color: Color(0xFF80868B),
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'ラボカレを開けませんでした',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'サーバーにつながりませんでした。通信を確かめて、もう一度お試しください。',
                    textAlign: TextAlign.center,
                    style: TextStyle(height: 1.7, color: Color(0xFF5F6368)),
                  ),
                  const SizedBox(height: 24),
                  FilledButton(
                    key: const ValueKey('startup-retry'),
                    onPressed: onRetry,
                    child: const Text('もう一度試す'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
