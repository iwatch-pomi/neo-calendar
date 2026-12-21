import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:neo_calendar/core/theme.dart';
import 'package:neo_calendar/core/wide_frame.dart';
import 'package:neo_calendar/data/memory_repository.dart';
import 'package:neo_calendar/data/providers.dart';
import 'package:neo_calendar/features/addons/ai/ai_models.dart';
import 'package:neo_calendar/features/addons/ai/ai_paywall.dart';
import 'package:neo_calendar/features/addons/ai/ai_providers.dart';
import 'package:neo_calendar/features/addons/ai/billing_service.dart';

void main() {
  group('Web 版の有料プラン', () {
    test('購入はできず、値段だけ見せる', () async {
      const billing = WebBillingService();
      expect(billing.canPurchase, isFalse);
      final offers = await billing.offers();
      expect(offers.map((o) => (o.plan, o.priceLabel)), [
        (AiPlan.mini, '¥150'),
        (AiPlan.plus, '¥480'),
      ]);
      await expectLater(
        billing.purchase(offers.first),
        throwsA(isA<BillingException>()),
      );
    });

    testWidgets('有料プランの画面では、iPhone アプリで加入するよう案内する', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            demoModeProvider.overrideWithValue(true),
            memoryRepositoryProvider.overrideWithValue(MemoryRepository()),
            billingServiceProvider.overrideWithValue(const WebBillingService()),
          ],
          child: MaterialApp(
            theme: buildTheme(NeoColors.light),
            home: const AiPaywallScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('ai-web-purchase')), findsOneWidget);
      expect(find.byKey(const ValueKey('ai-purchase')), findsNothing);
      expect(find.text('購入を復元'), findsNothing);
      expect(find.text('ライト'), findsOneWidget);
      expect(find.text('加入状況を確かめる'), findsOneWidget);
    });
  });

  group('横に広い画面', () {
    Future<double> widthSeen(WidgetTester tester, double screenWidth) async {
      tester.view
        ..physicalSize = Size(screenWidth, 900)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      late double seen;
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => WideFrame(child: child),
          home: Builder(
            builder: (context) {
              seen = MediaQuery.sizeOf(context).width;
              return const SizedBox();
            },
          ),
        ),
      );
      return seen;
    }

    testWidgets('PC では中央に程よい幅で表示し、スマホではそのまま', (tester) async {
      expect(await widthSeen(tester, 1280), WideFrame.maxWidth);
      expect(await widthSeen(tester, 390), 390);
    });
  });
}
