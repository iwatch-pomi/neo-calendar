import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:neo_calendar/app.dart';
import 'package:neo_calendar/core/settings.dart';
import 'package:neo_calendar/data/demo_seed.dart';
import 'package:neo_calendar/data/memory_repository.dart';
import 'package:neo_calendar/data/providers.dart';
import 'package:neo_calendar/features/addons/addon_registry.dart';
import 'package:neo_calendar/features/home_tabs.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  const base = ['home', 'tasks', 'calendar', 'addons', 'settings'];
  const ai = 'ai_assistant';
  const pack = 'plan_pack';

  List<HomeTabInfo> on(List<String> addons) => [
    for (final t in allHomeTabs)
      if (t.addon == null || addons.contains(t.id)) t,
  ];
  List<String> ids(List<HomeTabInfo> tabs) => [for (final t in tabs) t.id];

  group('タブの並び', () {
    test('初期設定では、AI はタブに出て、ほかのアドオンは隠した側に入る', () {
      final tabs = resolveHomeTabs(available: on([ai, 'culture', 'routine']));
      expect(ids(tabs.shown), [
        'home',
        'tasks',
        'calendar',
        ai,
        'addons',
        'settings',
      ]);
      expect(ids(tabs.hidden), ['routine', 'culture']);
      expect(ids(resolveHomeTabs(available: on([])).shown), base);
    });

    test('予定の自動調整・Googleカレンダー連携・着せかえは、タブにできない', () {
      final all = ids(allHomeTabs);
      expect(all, hasLength(9));
      for (final id in ['auto_shift', 'google_calendar', 'theme']) {
        expect(addonById(id), isNotNull, reason: id);
        expect(all, isNot(contains(id)));
      }
    });

    test('ホームと設定は、保存した内容が壊れていても必ず出る', () {
      final tabs = resolveHomeTabs(
        available: on([]),
        savedShown: ['calendar', 'calendar', 'unknown'],
        savedHidden: ['home', 'settings', 'tasks', 'addons'],
      );
      expect(ids(tabs.shown), ['home', 'calendar', 'settings']);
      expect(ids(tabs.hidden), ['tasks', 'addons']);
    });

    test('6つ出しているときに AI をオンにしても、選んだタブは消えず、AI は隠した側に入る', () {
      final tabs = resolveHomeTabs(
        available: on([ai, pack]),
        savedShown: ['home', pack, 'tasks', 'calendar', 'addons', 'settings'],
      );
      expect(tabs.shown, hasLength(maxHomeTabs));
      expect(ids(tabs.shown), contains(pack));
      expect(ids(tabs.hidden), [ai]);
    });

    test('多すぎるときは、後ろの隠せるものから外す', () {
      final tabs = resolveHomeTabs(
        available: on([ai, pack]),
        savedShown: [
          'settings',
          ai,
          'tasks',
          'calendar',
          'home',
          'addons',
          pack,
        ],
      );
      expect(ids(tabs.shown), [
        'settings',
        ai,
        'tasks',
        'calendar',
        'home',
        'addons',
      ]);
      expect(ids(tabs.hidden), [pack]);
    });

    test('オフにしたアドオンの位置は、並び替えても残る', () {
      expect(
        mergeUnavailableTabs(
          shown: ['home', 'calendar', 'tasks', 'settings'],
          previous: ['home', 'tasks', ai, 'calendar', 'settings'],
          available: {...base},
        ),
        ['home', 'calendar', 'tasks', ai, 'settings'],
      );
      expect(
        mergeUnavailableTabs(
          shown: ['home', 'settings'],
          previous: [ai, 'home', 'settings'],
          available: {...base},
        ),
        [ai, 'home', 'settings'],
      );
    });
  });

  group('画面', () {
    final now = DateTime(2026, 12, 1, 10, 40);
    late MemoryRepository repo;
    late SharedPreferences prefs;

    setUpAll(() => initializeDateFormatting('ja'));

    Future<ProviderContainer> pump(
      WidgetTester tester, {
      List<String> addons = const [],
      Map<String, Object> saved = const {},
      Size size = const Size(393, 852),
    }) async {
      tester.view
        ..physicalSize = size
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues(saved);
      prefs = await SharedPreferences.getInstance();
      repo = MemoryRepository();
      var seq = 0;
      await seedDemoData(repo, now: now, newId: () => 'seed${seq++}');
      for (final a in [ai, pack, 'culture', 'routine']) {
        await repo.setAddonEnabled(a, addons.contains(a));
      }
      final container = ProviderContainer(
        overrides: [
          demoModeProvider.overrideWithValue(true),
          clockProvider.overrideWithValue(() => now),
          memoryRepositoryProvider.overrideWithValue(repo),
          sharedPreferencesProvider.overrideWithValue(prefs),
        ],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const NeoCalendarApp(),
        ),
      );
      await tester.pumpAndSettle();
      return container;
    }

    Finder key(String k) => find.byKey(ValueKey(k));
    Future<void> tap(WidgetTester tester, String k) async {
      await tester.tap(key(k));
      await tester.pumpAndSettle();
    }

    Future<void> back(WidgetTester tester) async {
      await tester.tap(find.byType(BackButton).last);
      await tester.pumpAndSettle();
    }

    Future<void> openEditor(WidgetTester tester) async {
      await tap(tester, 'tab-settings');
      await tester.scrollUntilVisible(
        key('settings-tabs'),
        200,
        scrollable: find.byType(Scrollable).last,
      );
      await tap(tester, 'settings-tabs');
    }

    /// 下に出ているタブを、左から順に。
    List<String> bar(WidgetTester tester) {
      final found = [
        for (final t in allHomeTabs)
          if (key('tab-${t.id}').evaluate().isNotEmpty) t.id,
      ];
      return found..sort(
        (a, b) => tester
            .getCenter(key('tab-$a'))
            .dx
            .compareTo(tester.getCenter(key('tab-$b')).dx),
      );
    }

    testWidgets('ドラッグで並び替えると、タブの順番が変わって保存される', (tester) async {
      await pump(tester);
      expect(bar(tester), base);
      await openEditor(tester);

      // 「カレンダー」を1つ上へ
      final g = await tester.startGesture(
        tester.getCenter(key('tab-drag-calendar')),
      );
      await tester.pump(const Duration(milliseconds: 100));
      for (var i = 0; i < 6; i++) {
        await g.moveBy(const Offset(0, -10));
        await tester.pump(const Duration(milliseconds: 50));
      }
      await g.up();
      await tester.pumpAndSettle();
      await back(tester);

      const moved = ['home', 'calendar', 'tasks', 'addons', 'settings'];
      expect(bar(tester), moved);
      expect(prefs.getStringList('homeTabs.shown'), moved);
    });

    testWidgets('隠したタブは設定から開け、「設定」に戻れる', (tester) async {
      final container = await pump(tester);
      await openEditor(tester);
      // ホームと設定は隠せない
      expect(key('tab-hide-home'), findsNothing);
      expect(key('tab-hide-settings'), findsNothing);
      await tap(tester, 'tab-hide-tasks');
      await back(tester);
      expect(bar(tester), ['home', 'calendar', 'addons', 'settings']);

      await tester.scrollUntilVisible(
        key('settings-open-tasks'),
        -200,
        scrollable: find.byType(Scrollable).last,
      );
      expect(find.text('未配置 5件'), findsOneWidget);
      await tap(tester, 'settings-open-tasks');
      expect(container.read(homeTabProvider), HomeTab.tasks);
      expect(find.text('今日の空き時間にまとめて入れる'), findsOneWidget);
      await tap(tester, 'back-to-settings');
      expect(container.read(homeTabProvider), HomeTab.settings);
      expect(key('back-to-settings'), findsNothing);

      // Android の「戻る」でも設定に戻る（アプリは閉じない）
      await tap(tester, 'settings-open-tasks');
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(container.read(homeTabProvider), HomeTab.settings);
    });

    testWidgets('追加したアドオンをタブに出せて、オフにすると消え、オンに戻すと同じ位置に出る', (tester) async {
      await pump(tester, addons: ['culture']);
      // はじめは設定から開ける
      await tap(tester, 'tab-settings');
      await tap(tester, 'settings-open-culture');
      expect(find.text('継代培養'), findsOneWidget);
      await back(tester);

      await openEditor(tester);
      await tap(tester, 'tab-show-culture');
      await back(tester);
      const withCulture = [
        'home',
        'tasks',
        'calendar',
        'addons',
        'culture',
        'settings',
      ];
      expect(bar(tester), withCulture);
      await tap(tester, 'tab-culture');
      expect(find.text('継代培養'), findsOneWidget);
      expect(find.byType(BackButton), findsNothing);

      await repo.setAddonEnabled('culture', false);
      await tester.pumpAndSettle();
      expect(bar(tester), base);
      expect(find.text('研究室ミーティング'), findsOneWidget);
      await repo.setAddonEnabled('culture', true);
      await tester.pumpAndSettle();
      expect(bar(tester), withCulture);
    });

    testWidgets('6つまで出せる。いっぱいのときは追加できず、理由が出る', (tester) async {
      await pump(tester, addons: [ai, pack]);
      expect(bar(tester), hasLength(6));
      await openEditor(tester);
      expect(find.textContaining('6つまで'), findsOneWidget);
      expect(
        tester.widget<IconButton>(key('tab-show-$pack')).onPressed,
        isNull,
      );
      await tap(tester, 'tab-hide-addons');
      expect(find.textContaining('6つまで'), findsNothing);
      await tap(tester, 'tab-show-$pack');
      await back(tester);
      expect(bar(tester), ['home', 'tasks', 'calendar', ai, pack, 'settings']);

      // 初期設定に戻す
      await openEditor(tester);
      await tap(tester, 'tabs-reset');
      await back(tester);
      expect(bar(tester), [
        'home',
        'tasks',
        'calendar',
        ai,
        'addons',
        'settings',
      ]);
      expect(prefs.getStringList('homeTabs.shown'), isNull);
    });

    testWidgets('保存した並びで起動する。幅の狭いスマホで6つ出しても、はみ出さない', (tester) async {
      const saved = [
        'settings',
        'culture',
        'routine',
        pack,
        'home',
        'calendar',
      ];
      await pump(
        tester,
        addons: [pack, 'culture', 'routine'],
        saved: {
          'homeTabs.shown': saved,
          'homeTabs.hidden': ['tasks', 'addons'],
        },
        size: const Size(375, 667),
      );
      expect(bar(tester), saved);
      // どのタブから別の画面を開いても、エラーにならない
      for (final id in saved) {
        await tap(tester, 'tab-$id');
      }
      await openEditor(tester);
      expect(tester.takeException(), isNull);
    });
  });
}
