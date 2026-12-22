import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import 'app.dart';
import 'core/env.dart';
import 'core/page_url/page_url.dart';
import 'core/settings.dart';
import 'data/demo_seed.dart';
import 'data/memory_repository.dart';
import 'data/providers.dart';
import 'features/startup_error.dart';

/// 起動オプション（`--dart-define` で指定）
/// - `DEMO=true`        : Firebase を使わずデモモードで起動
/// - `DEMO_NOW=2026-12-01T10:40:00` : デモモードの現在時刻（スクリーンショット用）
const _forceDemo = bool.fromEnvironment('DEMO');
const _demoNow = String.fromEnvironment('DEMO_NOW');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('ja');

  var demo = _forceDemo;
  if (!demo) {
    // Web：ビルド時に渡した設定を使う（なければデモモード）。
    // iOS：ビルド時に渡した設定（Codemagic の環境変数）を優先し、
    // なければ ios/Runner/GoogleService-Info.plist を読む。
    // Android：ビルド時に渡した設定を使う（なければデモモード）。
    final options = kIsWeb
        ? Env.webFirebaseOptions
        : defaultTargetPlatform == TargetPlatform.android
        ? Env.androidFirebaseOptions
        : defaultTargetPlatform == TargetPlatform.iOS
        ? Env.iosFirebaseOptions
        : null;
    if (options == null &&
        (kIsWeb || defaultTargetPlatform == TargetPlatform.android)) {
      debugPrint('Firebaseが未設定のためデモモードで起動します');
      demo = true;
    } else {
      try {
        // Web では、部品（gstatic.com）の読み込みが広告ブロックなどで止められると、
        // エラーにならず待ち続けるので、時間を区切る
        await Firebase.initializeApp(options: options)
            .timeout(const Duration(seconds: 30));
      } catch (e) {
        debugPrint('Firebaseを始められませんでした: $e');
        if (options != null) {
          // 設定があるのに始められない。デモモードで始めると、入力した予定が保存されずに
          // 消えてしまうので、始められないことを伝えてやり直してもらう
          if (kIsWeb) {
            showStartupErrorPage();
          } else {
            runApp(const StartupErrorApp(onRetry: main));
          }
          return;
        }
        demo = true;
      }
    }
  }

  var clock = DateTime.now;
  if (demo && _demoNow.isNotEmpty) {
    final fixedNow = DateTime.parse(_demoNow);
    final launched = DateTime.now();
    clock = () => fixedNow.add(DateTime.now().difference(launched));
  }

  final memory = MemoryRepository();
  if (demo) {
    await seedDemoData(memory, now: clock(), newId: const Uuid().v4);
  }

  final prefs = await SharedPreferences.getInstance();

  runApp(
    ProviderScope(
      overrides: [
        demoModeProvider.overrideWithValue(demo),
        clockProvider.overrideWithValue(clock),
        memoryRepositoryProvider.overrideWithValue(memory),
        sharedPreferencesProvider.overrideWithValue(prefs),
      ],
      child: const NeoCalendarApp(),
    ),
  );
}
