import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:neo_calendar/core/settings.dart';
import 'package:neo_calendar/core/theme.dart';
import 'package:neo_calendar/data/providers.dart';
import 'package:neo_calendar/features/addons/ai/ai_models.dart';
import 'package:neo_calendar/features/addons/ai/ai_paywall.dart';
import 'package:neo_calendar/features/addons/ai/ai_providers.dart';
import 'package:neo_calendar/features/addons/ai/ai_service.dart';
import 'package:neo_calendar/features/addons/ai/billing_service.dart';
import 'package:neo_calendar/features/auth/auth_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// サーバーのまね：アカウントごとのプラン。
class _Server implements AiService {
  _Server(this.uid);
  final String? Function() uid;
  final plans = <String, AiPlan>{};
  bool down = false;

  @override
  Future<AiStatus> status() async {
    if (down) throw const AiException('プランを確認できませんでした');
    return AiStatus.fromJson({
      'plan': (plans[uid()] ?? AiPlan.none).name,
      'usage': {'remainingPercent': 100, 'exhausted': false},
      'modes': <String>[],
    });
  }

  @override
  Future<AiStatus> refreshPlan() => status();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// ストアと RevenueCat のまね：購入は端末に1つで、加入中は別のアカウントに移さない。
class _Store implements BillingService {
  _Store(this.server);
  final _Server server;
  int purchases = 0;
  int restores = 0;

  String? get _owner =>
      server.plans.entries.where((e) => e.value.isPaid).firstOrNull?.key;

  void _check() {
    if (_owner != null && _owner != server.uid()) {
      throw const BillingException(otherAccountMessage, otherAccount: true);
    }
  }

  @override
  PlanStore get store => PlanStore.appStore;

  @override
  bool canPurchase(AiStatus? status) => true;

  @override
  Future<String> manageUrl() async => '';

  @override
  Future<List<PlanOffer>> offers() async => [
    for (final p in AiPlan.paid)
      PlanOffer(plan: p, priceLabel: '¥${p.priceYen}'),
  ];

  @override
  Future<void> purchase(PlanOffer offer) async {
    purchases++;
    _check();
    server.plans[server.uid()!] = offer.plan;
  }

  @override
  Future<void> restore() async {
    restores++;
    _check();
  }
}

void main() {
  setUpAll(() => initializeDateFormatting('ja'));

  const a = AppUser(uid: 'a', email: 'taro@example.com');
  const b = AppUser(uid: 'b', email: 'hanako@example.com');

  late SharedPreferences prefs;
  late StreamController<AppUser?> users;
  late AppUser? user;
  late _Server server;
  late _Store store;
  late ProviderContainer container;

  void signIn(AppUser? u) {
    user = u;
    users.add(u);
  }

  Future<void> setUpApp() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    users = StreamController<AppUser?>()..add(a);
    user = a;
    server = _Server(() => user?.uid);
    store = _Store(server);
    container = ProviderContainer(
      retry: (_, _) => null,
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        currentUserProvider.overrideWith((ref) => users.stream),
        aiServiceProvider.overrideWithValue(server),
        billingServiceProvider.overrideWithValue(store),
      ],
    );
    addTearDown(container.dispose);
  }

  Future<void> openScreen(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1179, 2556);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    // アプリでは、いつもどこかの画面が見ている
    container.listen(currentUserProvider, (_, _) {});
    container.listen(aiStatusProvider, (_, _) {});
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: buildTheme(),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => openPaywall(context),
                child: const Text('開く'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tapText(WidgetTester tester, Finder f) async {
    await tester.ensureVisible(f);
    await tester.pumpAndSettle();
    await tester.tap(f);
    await tester.pumpAndSettle();
  }

  testWidgets('別のアカウントに切り替えても購入は移らず、戻れば使える', (tester) async {
    await tester.runAsync(setUpApp);
    await openScreen(tester);
    await tapText(tester, find.text('開く'));
    expect(find.textContaining('taro@example.com'), findsOneWidget);
    await tapText(tester, find.byKey(const ValueKey('ai-purchase')));
    expect(server.plans['a'], AiPlan.plus);
    expect(PurchaseOwner.read(prefs)!.uid, 'a');

    // 別のアカウントでは未加入。復元の前に、どのアカウントで加入したかを知らせる
    signIn(b);
    await tester.pumpAndSettle();
    expect(container.read(aiStatusProvider).value!.plan, AiPlan.none);
    await tapText(tester, find.text('開く'));
    await tapText(tester, find.text('購入を復元'));
    expect(find.textContaining('ta***@example.com'), findsOneWidget);
    await tapText(tester, find.text('やめる'));
    expect(store.restores, 0);

    // 続けても移らず、理由が分かる
    await tapText(tester, find.text('購入を復元'));
    await tapText(tester, find.text('このまま続ける'));
    expect(find.text('別のアカウントで使われています'), findsOneWidget);
    await tapText(tester, find.text('閉じる'));
    expect(PurchaseOwner.read(prefs)!.uid, 'a');
    await tester.pageBack();
    await tester.pumpAndSettle();

    signIn(a);
    await tester.pumpAndSettle();
    expect(container.read(aiStatusProvider).value!.plan, AiPlan.plus);
  });

  testWidgets('プランを確認できないときは、未加入と言わず、購入もさせない', (tester) async {
    await tester.runAsync(setUpApp);
    server.down = true;
    await openScreen(tester);
    await tapText(tester, find.text('開く'));
    expect(find.byKey(const ValueKey('paywall-unknown')), findsOneWidget);
    final button = tester.widget<FilledButton>(
      find.byKey(const ValueKey('ai-purchase')),
    );
    expect(button.onPressed, isNull);

    server
      ..down = false
      ..plans['a'] = AiPlan.plus;
    await tapText(tester, find.text('もう一度確かめる'));
    expect(find.byKey(const ValueKey('paywall-unknown')), findsNothing);
    expect(find.text('加入中のプランです'), findsOneWidget);
  });

  testWidgets('アカウントを切り替えた直後に確認できなくても、前のアカウントのプランを出さない', (tester) async {
    await tester.runAsync(setUpApp);
    await openScreen(tester);
    signIn(b);
    await tester.pumpAndSettle();
    expect(container.read(aiStatusProvider).value!.plan, AiPlan.none);
    server
      ..plans['a'] = AiPlan.plus
      ..down = true;
    signIn(a);
    await tester.pumpAndSettle();
    final s = container.read(aiStatusProvider);
    expect(s.hasError, isTrue);
    expect(s.hasValue, isFalse, reason: '前のアカウントの「未加入」が残っている');
  });

  test('メールアドレスの一部を伏せる', () {
    expect(maskEmail('taro@example.com'), 'ta***@example.com');
    expect(maskEmail('ab@example.com'), 'a***@example.com');
    expect(maskEmail(null), '');
    expect(maskEmail('x'), '');
  });

  test('加入したアカウントの記録は、本人のものだけ消す', () async {
    SharedPreferences.setMockInitialValues({});
    final p = await SharedPreferences.getInstance();
    await PurchaseOwner.save(p, uid: 'a', email: 'taro@example.com');
    await PurchaseOwner.forget(p, 'b');
    expect(PurchaseOwner.read(p)!.label, 'ta***@example.com');
    await PurchaseOwner.forget(p, 'a');
    expect(PurchaseOwner.read(p), isNull);
  });
}
