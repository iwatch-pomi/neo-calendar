import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:neo_calendar/app.dart';
import 'package:neo_calendar/core/app_install.dart';
import 'package:neo_calendar/core/settings.dart';
import 'package:neo_calendar/core/theme.dart';
import 'package:neo_calendar/data/memory_repository.dart';
import 'package:neo_calendar/data/providers.dart';
import 'package:neo_calendar/features/addons/ai/ai_models.dart';
import 'package:neo_calendar/features/addons/ai/ai_paywall.dart';
import 'package:neo_calendar/features/addons/ai/ai_providers.dart';
import 'package:neo_calendar/features/addons/ai/ai_service.dart';
import 'package:neo_calendar/features/addons/ai/billing_service.dart';
import 'package:neo_calendar/features/addons/ai/plan_contract.dart';
import 'package:neo_calendar/features/addons/store/store_links.dart';
import 'package:neo_calendar/features/auth/auth_service.dart';
import 'package:neo_calendar/features/settings/settings_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// iPhone と Web で、同じアカウントの有料プランを二重に買わないようにする。

final now = DateTime(2027, 2, 1, 12);

/// サーバーのまね：どこで契約しているか。
class _Server implements AiService {
  List<Map<String, Object?>> subs = [];
  bool webPurchase = true;
  bool down = false;
  final pages = <String>[];

  /// 次に聞かれたときから返すもの（画面を開いたあとに、ほかの端末で買った）。
  List<Map<String, Object?>>? afterOpen;

  AiStatus get _status => AiStatus.fromJson({
    'plan': subs.isEmpty ? 'none' : subs.last['plan'],
    'usage': {'remainingPercent': 100, 'exhausted': false},
    'modes': <String>[],
    'subscriptions': subs,
    'webPurchase': webPurchase,
  });

  @override
  Future<AiStatus> status() async => _status;

  @override
  Future<AiStatus> refreshPlan() async {
    if (down) throw const AiException('プランを確認できませんでした');
    if (afterOpen != null) subs = afterOpen!;
    return _status;
  }

  @override
  Future<String> webCheckoutUrl(AiPlan plan, {required String origin}) async {
    pages.add('checkout:${plan.name}:$origin');
    return 'https://checkout.stripe.com/c/1';
  }

  @override
  Future<String> webPortalUrl({required String origin}) async {
    pages.add('portal:$origin');
    return 'https://billing.stripe.com/p/1';
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// App Store のまね。
class _AppStore implements BillingService {
  int purchases = 0;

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
  Future<void> purchase(PlanOffer offer) async => purchases++;
  @override
  Future<void> restore() async {}
}

Map<String, Object?> sub(
  String store, {
  String plan = 'plus',
  bool renew = true,
  bool issue = false,
  DateTime? until,
}) => {
  'store': store,
  'plan': plan,
  'expiresAt': (until ?? DateTime(2027, 3, 1)).toUtc().toIso8601String(),
  'willRenew': renew,
  'billingIssue': issue,
};

void main() {
  setUpAll(() => initializeDateFormatting('ja'));
  tearDown(() => debugDefaultTargetPlatformOverride = null);

  late _Server server;
  late _AppStore appStore;
  late List<String> opened;
  late WebBillingService web;
  late SharedPreferences prefs;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    server = _Server();
    appStore = _AppStore();
    opened = [];
    web = WebBillingService(
      ai: server,
      origin: () => 'https://app.labcale.com',
      open: opened.add,
    );
  });

  final button = find.byKey(const ValueKey('ai-purchase'));
  bool enabled(WidgetTester t) => t.widget<FilledButton>(button).enabled;

  Future<void> open(WidgetTester tester, BillingService billing) async {
    tester.view
      ..physicalSize = const Size(1179, 6000)
      ..devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: [
          clockProvider.overrideWithValue(() => now),
          sharedPreferencesProvider.overrideWithValue(prefs),
          currentUserProvider.overrideWith(
            (ref) =>
                Stream.value(const AppUser(uid: 'a', email: 'a@example.com')),
          ),
          aiServiceProvider.overrideWithValue(server),
          billingServiceProvider.overrideWithValue(billing),
        ],
        child: MaterialApp(
          theme: buildTheme(NeoColors.light),
          home: const AiPaywallScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> buy(WidgetTester tester) async {
    await tester.tap(button);
    await tester.pump();
    // Stripe の画面へ移るあいだの待ち・購入の反映の待ちを進める
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();
  }

  group('もう片方で契約中なら、購入ボタンを止める', () {
    testWidgets('iPhone：Web で契約中', (tester) async {
      server.subs = [sub('stripe')];
      await open(tester, appStore);
      expect(find.text('Web で契約中'), findsNWidgets(2));
      expect(enabled(tester), isFalse);
      expect(find.textContaining('次の更新日 2027/3/1'), findsOneWidget);
      // App Store の審査で必要な「購入を復元」は残す
      expect(find.text('購入を復元'), findsOneWidget);
      // ほかのプランを選んでも買えない
      await tester.tap(find.text('ミニ'));
      await tester.pumpAndSettle();
      expect(enabled(tester), isFalse);
      // Web の値段や購入へは誘導しない
      expect(find.byKey(const ValueKey('contract-manage')), findsNothing);
    });

    testWidgets('Web：App Store で契約中', (tester) async {
      server.subs = [sub('app_store', plan: 'mini')];
      await open(tester, web);
      expect(find.text('App Store で契約中'), findsNWidgets(2));
      expect(enabled(tester), isFalse);
      expect(find.textContaining('「サブスクリプション」から行えます'), findsOneWidget);
    });

    testWidgets('解約済みでも期限までは止め、いつまでかを伝える', (tester) async {
      server.subs = [sub('stripe', renew: false)];
      await open(tester, appStore);
      expect(enabled(tester), isFalse);
      expect(find.textContaining('解約済み（2027/3/1 まで使えます'), findsOneWidget);
      expect(find.textContaining('期限が過ぎると、ここから加入できる'), findsOneWidget);
    });

    testWidgets('画面を開いたあとにほかの端末で買っていても、買う直前に気づいて止める', (tester) async {
      await open(tester, appStore);
      expect(enabled(tester), isTrue);
      server.afterOpen = [sub('stripe')];
      await buy(tester);
      expect(appStore.purchases, 0);
      expect(find.textContaining('二重に請求されないよう、加入を止めました'), findsOneWidget);
      expect(enabled(tester), isFalse);
    });

    testWidgets('サーバーに確かめられないときは買わせない', (tester) async {
      await open(tester, appStore);
      server.down = true;
      await buy(tester);
      expect(appStore.purchases, 0);
      await open(tester, web);
      await buy(tester);
      expect(opened, isEmpty);
    });

    testWidgets('契約がなければ、iPhone ではこれまでどおり買える', (tester) async {
      await open(tester, appStore);
      await buy(tester);
      expect(appStore.purchases, 1);
    });
  });

  group('Web での申し込みと管理', () {
    testWidgets('選んだプランで、Stripe の画面へ移る', (tester) async {
      await open(tester, web);
      expect(find.text('ライトに加入（¥480/月）'), findsOneWidget);
      expect(find.text('購入を復元'), findsNothing);
      expect(find.textContaining('Apple ID'), findsNothing);
      expect(find.textContaining('自動で更新'), findsOneWidget);
      expect(find.text('特定商取引法に基づく表記'), findsOneWidget);
      await buy(tester);
      expect(server.pages, ['checkout:plus:https://app.labcale.com']);
      expect(opened, ['https://checkout.stripe.com/c/1']);
      // この端末の購入の持ち主としては覚えない（ストアの購入ではないため）
      expect(PurchaseOwner.read(prefs), isNull);
    });

    testWidgets('Web で契約中なら、変更と管理ができる', (tester) async {
      server.subs = [sub('stripe', plan: 'mini')];
      await open(tester, web);
      expect(find.text('ライトに変更（¥480/月）'), findsOneWidget);
      expect(enabled(tester), isTrue);
      await tester.tap(find.byKey(const ValueKey('contract-manage')));
      await tester.pump(const Duration(seconds: 10));
      expect(opened, ['https://billing.stripe.com/p/1']);
    });

    testWidgets('支払いに失敗しているときは、買い直さずに支払い方法を直してもらう', (tester) async {
      server.subs = [sub('stripe', issue: true, until: DateTime(2027, 1, 20))];
      await open(tester, web);
      expect(enabled(tester), isFalse);
      expect(find.textContaining('今は使えません'), findsOneWidget);
      expect(find.text('お支払い方法を直す'), findsOneWidget);
    });

    testWidgets('申し込みを始めていないあいだは、iPhone アプリを案内する', (tester) async {
      server.webPurchase = false;
      await open(tester, web);
      expect(button, findsNothing);
      expect(find.byKey(const ValueKey('ai-web-purchase')), findsOneWidget);
      expect(find.text('特定商取引法に基づく表記'), findsNothing);
    });

    test('Stripe 以外のページへは移らない（サーバーの返事がおかしいとき）', () {
      expect(isStripePage('https://checkout.stripe.com/c/1'), isTrue);
      expect(isStripePage('https://evilstripe.com/c/1'), isFalse);
      expect(isStripePage('javascript:alert(1)'), isFalse);
    });
  });

  group('両方で契約しているとき', () {
    testWidgets('二重に請求されていることと、それぞれの解約の場所を伝える', (tester) async {
      server.subs = [sub('app_store'), sub('stripe')];
      await open(tester, web);
      expect(find.byKey(const ValueKey('paywall-double')), findsOneWidget);
      expect(find.byKey(const ValueKey('contract-appStore')), findsOneWidget);
      expect(find.byKey(const ValueKey('contract-web')), findsOneWidget);
      expect(enabled(tester), isFalse);
    });

    test('片方を解約済みなら、二重の請求ではない', () {
      AiStatus of(List<Map<String, Object?>> subs) =>
          AiStatus.fromJson({'plan': 'plus', 'subscriptions': subs});
      expect(isDoubleBilled(of([sub('app_store'), sub('stripe')])), isTrue);
      expect(
        isDoubleBilled(of([sub('app_store', renew: false), sub('stripe')])),
        isFalse,
      );
      expect(isDoubleBilled(of([sub('stripe')])), isFalse);
      expect(
        ContractNotice.of(of([sub('stripe', issue: true)])),
        ContractNotice.billingIssue,
      );
      // 前のサーバー（契約の一覧を返さない）でも動く
      expect(AiStatus.fromJson({'plan': 'plus'}).subscriptions, isEmpty);
      expect(
        AiStatus.fromJson({
          'plan': 'plus',
          'subscriptions': [
            {'store': 'unknown'},
          ],
        }).subscriptions,
        isEmpty,
      );
    });
  });

  group('アプリ全体', () {
    late MemoryRepository repo;
    Future<void> openApp(
      WidgetTester tester, {
      Uri? page,
      AppInstall install = const AppInstall(),
      List<String>? cleared,
    }) async {
      tester.view
        ..physicalSize = const Size(1179, 2556)
        ..devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      repo = MemoryRepository();
      await tester.pumpWidget(
        ProviderScope(
          retry: (_, _) => null,
          overrides: [
            demoModeProvider.overrideWithValue(true),
            clockProvider.overrideWithValue(() => now),
            sharedPreferencesProvider.overrideWithValue(prefs),
            memoryRepositoryProvider.overrideWithValue(repo),
            aiServiceProvider.overrideWithValue(server),
            billingServiceProvider.overrideWithValue(web),
            pageUriProvider.overrideWithValue(page),
            removePageQueryProvider.overrideWithValue(
              () => cleared?.add('cleared'),
            ),
            appInstallProvider.overrideWithValue(install),
          ],
          child: const NeoCalendarApp(),
        ),
      );
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
    }

    testWidgets('支払いから戻ったら、プランが使えることを知らせて、URL を元に戻す', (tester) async {
      server.subs = [sub('stripe')];
      final cleared = <String>[];
      await openApp(
        tester,
        page: Uri.parse('https://app.labcale.com/?purchase=done'),
        cleared: cleared,
      );
      expect(find.text('ライトプランになりました'), findsOneWidget);
      expect(cleared, ['cleared']);
    });

    testWidgets('URL を書き換えただけでは、プランは変わらない', (tester) async {
      await openApp(
        tester,
        page: Uri.parse('https://app.labcale.com/?purchase=done'),
      );
      await tester.pump(const Duration(seconds: 10));
      await tester.pump();
      expect(find.text('ライトプランになりました'), findsNothing);
      expect(find.textContaining('お支払いを確認しています'), findsOneWidget);
      await tester.pump(const Duration(seconds: 10));
    });

    testWidgets('申し込みをやめて戻ったら、請求がないことを伝える', (tester) async {
      await openApp(
        tester,
        page: Uri.parse('https://app.labcale.com/?purchase=cancelled'),
      );
      expect(find.textContaining('請求はありません'), findsOneWidget);
    });

    testWidgets('契約の管理から戻ったら、支払いの問題をホームの上にも出す', (tester) async {
      server.subs = [sub('stripe', issue: true)];
      await openApp(
        tester,
        page: Uri.parse('https://app.labcale.com/?purchase=return'),
      );
      expect(find.byType(AiPaywallScreen), findsOneWidget);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('banner-contract')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Android のブラウザでは「ホーム画面に追加」を出し、閉じたら出さない', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      final install = _Install();
      await openApp(tester, install: install);
      final banner = find.byKey(const ValueKey('banner-install'));
      expect(banner, findsOneWidget);
      // ブラウザの確認を出せないときは、手順を見せる
      await tester.tap(find.text('追加する'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Chrome でこのページを開く'), findsOneWidget);
      await tester.tap(find.text('閉じる'));
      await tester.pumpAndSettle();
      install.canPrompt = true;
      await tester.tap(find.text('追加する'));
      await tester.pumpAndSettle();
      expect(install.prompts, 1);
      await tester.tap(find.byTooltip('閉じる'));
      await tester.pumpAndSettle();
      expect(banner, findsNothing);
      expect(prefs.getBool('installBannerDismissed'), isTrue);
      // 設定からは、いつでも追加できる
      await tester.tap(find.byKey(const ValueKey('tab-settings')));
      await tester.pumpAndSettle();
      await tester.dragUntilVisible(
        find.byKey(const ValueKey('settings-install')),
        find.byType(ListView).last,
        const Offset(0, -200),
      );
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('スマホのアプリでは、案内を上に出さない', (tester) async {
      await openApp(tester);
      expect(find.byKey(const ValueKey('banner-install')), findsNothing);
    });

    testWidgets('PC のブラウザでは、案内を上に出さない', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      await openApp(tester, install: _Install());
      expect(find.byKey(const ValueKey('banner-install')), findsNothing);
      debugDefaultTargetPlatformOverride = null;
    });
  });

  test('アカウントの削除：Web の契約は終わり、App Store の契約は本人が解約する', () {
    AiStatus of(List<String> stores) => AiStatus.fromJson({
      'plan': 'plus',
      'subscriptions': [for (final s in stores) sub(s)],
    });
    expect(deletePaymentNote(of(['stripe'])), contains('すぐに終わり'));
    expect(deletePaymentNote(of(['stripe'])), isNot(contains('App Store')));
    expect(deletePaymentNote(of(['app_store'])), contains('支払いが止まりません'));
    expect(
      deletePaymentNote(of(['app_store', 'stripe'])),
      allOf(contains('すぐに終わり'), contains('支払いが止まりません')),
    );
    // 分からないときは、止まらないほうを伝える
    expect(deletePaymentNote(null), contains('支払いが止まりません'));
  });

  test('iPhone 版の契約の文言に、ほかの OS やストアの名前を出さない', () {
    final other = RegExp('android|アンドロイド|google ?play', caseSensitive: false);
    for (final store in PlanStore.values) {
      for (final renew in [true, false]) {
        final s = PlanSubscription(
          store: store,
          plan: AiPlan.plus,
          expiresAt: now,
          willRenew: renew,
        );
        for (final text in [
          storeLabel(store, here: PlanStore.appStore),
          manageWhere(store, here: PlanStore.appStore),
          elsewhereMessage(s, here: PlanStore.appStore),
          contractSummary(s, now),
        ]) {
          expect(text, isNot(contains(other)));
          // Web の値段・購入へも誘導しない
          expect(text, isNot(contains('http')));
        }
      }
    }
  });
}

class _Install extends AppInstall {
  _Install();
  int prompts = 0;

  @override
  bool get available => true;
  @override
  bool canPrompt = false;
  @override
  Future<bool> prompt() async {
    prompts++;
    return true;
  }
}
