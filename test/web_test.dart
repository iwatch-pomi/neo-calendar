import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:neo_calendar/core/theme.dart';
import 'package:neo_calendar/core/responsive.dart';
import 'package:neo_calendar/data/memory_repository.dart';
import 'package:neo_calendar/data/providers.dart';
import 'package:neo_calendar/features/addons/ai/ai_models.dart';
import 'package:neo_calendar/features/addons/ai/ai_paywall.dart';
import 'package:neo_calendar/features/addons/ai/ai_providers.dart';
import 'package:neo_calendar/features/addons/ai/ai_service.dart';
import 'package:neo_calendar/features/addons/ai/billing_service.dart';

class _NoWeb implements AiService {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('Web 版の有料プラン', () {
    test('申し込みを始めるまでは購入できず、値段だけ見せる', () async {
      final billing = WebBillingService(ai: _NoWeb());
      expect(billing.canPurchase(AiStatus.none), isFalse);
      expect(billing.canPurchase(null), isFalse);
      final offers = await billing.offers();
      expect(offers.map((o) => (o.plan, o.priceLabel)), [
        (AiPlan.mini, '¥150'),
        (AiPlan.plus, '¥480'),
      ]);
    });

    testWidgets('有料プランの画面では、iPhone アプリで加入するよう案内する', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            demoModeProvider.overrideWithValue(true),
            memoryRepositoryProvider.overrideWithValue(MemoryRepository()),
            billingServiceProvider.overrideWithValue(
              WebBillingService(ai: _NoWeb()),
            ),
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
          home: ReadableWidth(
            child: Builder(
              builder: (context) {
                seen = MediaQuery.sizeOf(context).width;
                return const SizedBox();
              },
            ),
          ),
        ),
      );
      return seen;
    }

    testWidgets('一覧などは PC では読みやすい幅にし、スマホではそのまま', (tester) async {
      expect(await widthSeen(tester, 1280), Responsive.readableWidth);
      expect(await widthSeen(tester, 390), 390);
    });

    testWidgets('PC では、開いた画面を中央のパネルにする', (tester) async {
      tester.view
        ..physicalSize = const Size(1280, 900)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      late double seen;
      final nav = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: nav,
          theme: ThemeData(pageTransitionsTheme: panelPageTransitionsTheme),
          home: const Scaffold(body: Text('ホーム')),
        ),
      );
      nav.currentState!.push(
        MaterialPageRoute<void>(
          builder: (context) {
            seen = MediaQuery.sizeOf(context).width;
            return const Scaffold(body: Text('開いた画面'));
          },
        ),
      );
      await tester.pumpAndSettle();
      expect(seen, Responsive.pageWidth);
    });
  });
}
