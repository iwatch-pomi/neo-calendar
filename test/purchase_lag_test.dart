import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:neo_calendar/app.dart';
import 'package:neo_calendar/data/demo_seed.dart';
import 'package:neo_calendar/data/memory_repository.dart';
import 'package:neo_calendar/data/providers.dart';
import 'package:neo_calendar/features/addons/ai/ai_models.dart';
import 'package:neo_calendar/features/addons/ai/ai_providers.dart';
import 'package:neo_calendar/features/addons/ai/ai_service.dart';
import 'package:neo_calendar/features/addons/ai/billing_service.dart';

/// 購入がサーバーに届くまで遅れる AI サービス：購入のあと、[lag] 回聞かれるまでは無料のまま答える。
class LaggyAiService extends DemoAiService {
  LaggyAiService({
    required super.getBlocks,
    required super.now,
    required super.newId,
    required super.store,
  });

  AiPlan? _pending;
  int _lag = 0;
  int refreshes = 0;

  void purchased(AiPlan plan, int lag) {
    _pending = plan;
    _lag = lag;
  }

  void _tick() {
    if (_pending == null) return;
    if (_lag > 0) {
      _lag--;
      return;
    }
    plan = _pending!;
    _pending = null;
  }

  @override
  Future<AiStatus> status() {
    _tick();
    return super.status();
  }

  @override
  Future<AiStatus> refreshPlan() {
    refreshes++;
    _tick();
    return super.refreshPlan();
  }
}

void main() {
  final now = DateTime(2026, 12, 1, 10, 40);
  setUpAll(() => initializeDateFormatting('ja'));

  late MemoryRepository repo;
  late LaggyAiService ai;

  Future<void> pumpApp(WidgetTester tester, {required int lag}) async {
    tester.view.physicalSize = const Size(1179, 2556);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    repo = MemoryRepository();
    var seq = 0;
    await seedDemoData(repo, now: now, newId: () => 'seed${seq++}');
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          demoModeProvider.overrideWithValue(true),
          clockProvider.overrideWithValue(() => now),
          memoryRepositoryProvider.overrideWithValue(repo),
          demoAiServiceProvider.overrideWith(
            (ref) => ai = LaggyAiService(
              getBlocks: repo.getBlocks,
              now: () => now,
              newId: () => 'ai${seq++}',
              store: ref.read(demoAiStoreProvider),
            ),
          ),
          billingServiceProvider.overrideWith(
            (ref) => DemoBillingService(
              onPurchased: (plan) => ai.purchased(plan, lag),
            ),
          ),
        ],
        child: const NeoCalendarApp(),
      ),
    );
    await tester.pumpAndSettle();
  }

  final aiSwitch = find.byKey(const ValueKey('addon-switch-$aiAddonId'));

  Future<bool> aiEnabled() async =>
      (await repo.watchAddonEnabled().first)[aiAddonId] ?? false;

  /// アドオン一覧で AI のスイッチを押す。
  Future<void> tapAiSwitch(WidgetTester tester) async {
    await tester.dragUntilVisible(
      aiSwitch,
      find.byType(ListView).first,
      const Offset(0, -300),
    );
    await tester.pumpAndSettle();
    await tester.tap(aiSwitch);
    await tester.pumpAndSettle();
  }

  Future<void> buy(WidgetTester tester) async {
    final purchase = find.byKey(const ValueKey('ai-purchase'));
    await tester.ensureVisible(purchase);
    await tester.pumpAndSettle();
    await tester.tap(purchase);
    // 反映を待って聞き直すあいだ（2秒ずつ）を進める
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(seconds: 2));
    }
    await tester.pumpAndSettle();
  }

  Future<void> openAddons(WidgetTester tester) async {
    await tester.tap(find.text('アドオン').last);
    await tester.pumpAndSettle();
  }

  testWidgets('購入の反映が数秒遅れても、待って確かめ、そのままオンになる', (tester) async {
    await pumpApp(tester, lag: 2);
    await openAddons(tester);
    await tapAiSwitch(tester);
    expect(find.byKey(const ValueKey('ai-purchase')), findsOneWidget);

    await buy(tester);
    // 有料プランの画面は自動で閉じて、AIがオンになっている
    expect(find.byKey(const ValueKey('ai-purchase')), findsNothing);
    expect(await aiEnabled(), isTrue);
  });

  testWidgets('反映がもっと遅れて戻るボタンで戻っても、もう一度有料プランの画面は出ない', (tester) async {
    await pumpApp(tester, lag: 5);
    await openAddons(tester);
    await tapAiSwitch(tester);
    await buy(tester);
    // まだ反映されていないので、画面に残って知らせる
    expect(find.text('購入を確認しています。反映まで少しお待ちください'), findsOneWidget);

    // 左上の戻るボタンで戻る → 閉じたときにも聞き直す
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(await aiEnabled(), isFalse);

    // もう一度スイッチを押すと、聞き直して有料プランだとわかり、そのままオンになる
    await tapAiSwitch(tester);
    expect(find.byKey(const ValueKey('ai-purchase')), findsNothing);
    expect(await aiEnabled(), isTrue);
  });

  testWidgets('ミニからライトに変えたとき、ライトが反映されるまで待つ（ミニのままで閉じない）', (tester) async {
    await pumpApp(tester, lag: 2);
    ProviderScope.containerOf(tester.element(find.byType(NeoCalendarApp)))
        .read(demoAiServiceProvider);
    ai.plan = AiPlan.mini;
    await openAddons(tester);
    await tapAiSwitch(tester);
    expect(find.textContaining('ライトに変更（'), findsOneWidget);
    await buy(tester);
    expect(ai.plan, AiPlan.plus);
    expect(find.text('ミニプランになりました'), findsNothing);
    expect(await aiEnabled(), isTrue);
  });
}
