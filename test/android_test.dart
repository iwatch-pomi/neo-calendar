import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:neo_calendar/core/app_platform.dart';
import 'package:neo_calendar/core/env.dart';
import 'package:neo_calendar/core/theme.dart';
import 'package:neo_calendar/data/memory_repository.dart';
import 'package:neo_calendar/data/providers.dart';
import 'package:neo_calendar/features/addons/ai/ai_models.dart';
import 'package:neo_calendar/features/addons/ai/ai_paywall.dart';
import 'package:neo_calendar/features/addons/ai/ai_providers.dart';
import 'package:neo_calendar/features/addons/ai/billing_service.dart';
import 'package:purchases_flutter/purchases_flutter.dart' show Store;

/// iPhone 版と Android 版で、ストア（App Store / Google Play）に合わせて変わるところ。
void main() {
  tearDown(() => debugDefaultTargetPlatformOverride = null);

  group('端末ごとのストア', () {
    test('Android は Google Play、iPhone は App Store', () {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      expect(AppPlatform.current, AppPlatform.android);
      expect(AppPlatform.current.storeName, 'Google Play');
      expect(
        Env.manageSubscriptionsUrl,
        'https://play.google.com/store/account/subscriptions?package=com.iwatchsan.neocalendar',
      );
      expect(AppPlatform.current.billingNotes.join(), contains('Google Play'));

      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      expect(AppPlatform.current, AppPlatform.ios);
      expect(
        Env.manageSubscriptionsUrl,
        'https://apps.apple.com/account/subscriptions',
      );
      expect(Env.termsUrl, Env.appleEulaUrl);
      expect(AppPlatform.current.billingNotes.join(), contains('Apple ID'));
    });

    Future<void> pumpPaywall(WidgetTester tester) async {
      // 画面の下の注意書きとリンクまで一度に見えるよう、縦に長くする
      tester.view
        ..physicalSize = const Size(1179, 6000)
        ..devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            demoModeProvider.overrideWithValue(true),
            memoryRepositoryProvider.overrideWithValue(MemoryRepository()),
            billingServiceProvider.overrideWithValue(
              DemoBillingService(onPurchased: (_) {}),
            ),
          ],
          child: MaterialApp(
            theme: buildTheme(NeoColors.light),
            home: const AiPaywallScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('Android の購入の画面では、Google Play での支払いと解約を案内する', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      await pumpPaywall(tester);
      expect(find.textContaining('Google Play'), findsWidgets);
      expect(find.textContaining('Apple ID'), findsNothing);
      expect(find.text('利用規約'), findsOneWidget);
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('iPhone の購入の画面では、Apple ID での支払いと EULA を案内する', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      await pumpPaywall(tester);
      expect(find.textContaining('Apple ID'), findsWidgets);
      expect(find.textContaining('Google Play'), findsNothing);
      expect(find.text('利用規約（EULA）'), findsOneWidget);
      debugDefaultTargetPlatformOverride = null;
    });
  });

  // App Store の審査（Guideline 2.3.10）：iPhone 版と、iPhone 版から開くページに、
  // ほかの OS やストアの名前を出さない
  group('iPhone 版に Android の話を出さない', () {
    final other = RegExp('android|アンドロイド|google ?play', caseSensitive: false);

    for (final path in [
      'docs/privacy-policy.md',
      'docs/terms.md',
      'docs/delete-account.md',
      'store/public/index.html',
      'store/public/addon.html',
      'store/public/pack.html',
      'store/public/theme.html',
      'home/public/index.html',
    ]) {
      test('アプリから開くページ：$path', () {
        expect(File(path).readAsStringSync(), isNot(contains(other)));
      });
    }

    test('有料プランの文言', () {
      expect(webPurchaseMessage, isNot(contains(other)));
      expect(
        () => planChangeFor(
          plan: AiPlan.plus,
          productId: 'neocalendar_ai_plus_monthly',
          active: const [
            (
              productId: 'neocalendar_mini_monthly',
              store: Store.playStore,
              willRenew: true,
            ),
          ],
          android: false,
        ),
        throwsA(
          isA<BillingException>().having(
            (e) => e.message,
            'message',
            isNot(contains(other)),
          ),
        ),
      );
    });
  });
}
