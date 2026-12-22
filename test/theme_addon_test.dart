import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:neo_calendar/app.dart';
import 'package:neo_calendar/core/theme.dart';
import 'package:neo_calendar/data/demo_seed.dart';
import 'package:neo_calendar/data/memory_repository.dart';
import 'package:neo_calendar/data/models.dart';
import 'package:neo_calendar/data/providers.dart';
import 'package:neo_calendar/features/addons/store/store_links.dart';
import 'package:neo_calendar/features/addons/theme/app_icons.dart';
import 'package:neo_calendar/features/addons/theme/app_theme.dart';
import 'package:neo_calendar/features/addons/theme/theme_addon.dart';
import 'package:neo_calendar/features/home_shell.dart';

Map<String, Object?> _theme({
  String name = 'テスト',
  String primary = '#2F7BD8',
  String? background,
  String? corner,
  String? events,
}) => {
  'name': name,
  'colors': {'primary': primary, 'background': ?background},
  'design': {'corner': ?corner, 'events': ?events},
};

void main() {
  setUpAll(() => initializeDateFormatting('ja'));

  group('着せかえのデータ', () {
    test('正しい着せかえを読む（デザインは省略できる）', () {
      final t = parseStoreTheme(
        _theme(
          name: ' オーシャン ',
          background: '#F8FBFF',
          corner: 'round',
          events: 'outline',
        ),
        id: 'ocean',
      );
      expect(t.name, 'オーシャン');
      expect(t.primary, const Color(0xFF2F7BD8));
      expect(t.background, const Color(0xFFF8FBFF));
      expect(t.corner, CornerStyle.round);
      expect(t.events, EventStyle.outline);

      final plain = parseStoreTheme(_theme(), id: 'plain');
      expect(plain.background, const Color(0xFFFFFFFF));
      expect(plain.corner, CornerStyle.normal);
      expect(plain.events, EventStyle.fill);
    });

    test('読みにくい色・壊れた着せかえは取り込まない', () {
      final bad = <Object?>[
        null,
        {'name': 'x'},
        _theme(name: ''),
        _theme(name: 'あ' * 21),
        _theme(primary: 'blue'),
        _theme(primary: '#12345'),
        // 白い文字が読めない明るすぎるメインカラー
        _theme(primary: '#FFE066'),
        // 暗い背景（文字はチャコールなので読めない）
        _theme(background: '#202124'),
        _theme(corner: 'triangle'),
        _theme(events: 'blink'),
      ];
      for (final json in bad) {
        expect(
          () => parseStoreTheme(json, id: 'x'),
          throwsA(isA<ThemeFormatException>()),
          reason: '$json',
        );
      }
      expect(
        () => parseStoreTheme(_theme(), id: '../x'),
        throwsA(isA<ThemeFormatException>()),
      );
    });

    test('メインカラーから色を組み立て、デザインを反映する', () {
      final c = NeoColors.from(
        primary: const Color(0xFFD9577F),
        background: const Color(0xFFFFFAFB),
        cornerScale: 1.45,
        outlineEvents: true,
      );
      expect(c.primary, const Color(0xFFD9577F));
      expect(c.timelineBg, const Color(0xFFFFFAFB));
      expect(c.r(10), closeTo(14.5, 0.001));
      final flex = Block(
        id: 'b',
        title: 'レポート',
        start: DateTime(2026, 12, 1, 10),
        end: DateTime(2026, 12, 1, 11),
        kind: BlockKind.flex,
      );
      // 枠線のデザイン：塗りは背景と同じ、枠はメインカラー
      expect(c.eventFill(flex), c.timelineBg);
      expect(c.eventBorder(flex), isNot(Colors.transparent));
      // ふつうのデザイン：塗りあり、枠なし
      final filled = NeoColors.from(primary: const Color(0xFFD9577F));
      expect(filled.eventBorder(flex), Colors.transparent);
      expect(filled.eventFill(flex), isNot(filled.timelineBg));
    });

    test('追加・選ぶ・デザインを変える・消すが設定に残る', () {
      final sakura = parseStoreTheme(
        _theme(name: 'さくら', primary: '#D9577F', corner: 'round'),
        id: 'sakura',
      );
      var s = const ThemeSettings();
      expect(s.theme.id, defaultThemeId);

      s = ThemeSettings.fromConfig(s.install(sakura));
      expect(s.theme, sakura);
      expect(s.all.map((t) => t.id), ['mint', 'mono', 'sakura']);
      expect(s.effectiveCorner, CornerStyle.round);

      s = ThemeSettings.fromConfig(s.withDesign(corner: CornerStyle.square));
      expect(s.effectiveCorner, CornerStyle.square);
      expect(s.colors.cornerScale, CornerStyle.square.scale);

      // 選び直すと、おすすめのデザインに戻る
      s = ThemeSettings.fromConfig(s.select('sakura'));
      expect(s.effectiveCorner, CornerStyle.round);

      // 選んでいる着せかえを消すと、ミントに戻る
      final removed = s.uninstall('sakura');
      expect(removed[ThemeSettings.installedKey], isEmpty);
      s = ThemeSettings.fromConfig(removed);
      expect(s.theme.id, defaultThemeId);
      expect(s.all.map((t) => t.id), ['mint', 'mono']);
    });

    test('知らない着せかえを選んでいても、ミントで動く', () {
      final s = ThemeSettings.fromConfig({
        ThemeSettings.selectedKey: 'gone',
        ThemeSettings.installedKey: [
          {'id': 'broken', 'name': 'x'},
        ],
      });
      expect(s.theme.id, defaultThemeId);
      expect(s.installed, isEmpty);
    });
  });

  group('ストアとアプリの着せかえ・アイコン', () {
    final catalog = jsonDecode(
      File('store/public/catalog.json').readAsStringSync(),
    ) as Map<String, Object?>;

    test('一覧の着せかえは、どれもアプリで取り込めて、一覧の色と同じ', () {
      final themes = (catalog['themes']! as List).cast<Map<String, Object?>>();
      final files = Directory('store/public/themes')
          .listSync()
          .whereType<File>()
          .map((f) => f.uri.pathSegments.last.replaceAll('.json', ''))
          .toSet();
      expect(themes.map((t) => t['id']).toSet(), files);
      for (final entry in themes) {
        final id = entry['id']! as String;
        final t = parseStoreTheme(
          jsonDecode(File('store/public/themes/$id.json').readAsStringSync()),
          id: id,
        );
        expect(entry['name'], t.name, reason: id);
        final colors = t.toMap()['colors']! as Map;
        expect(entry['primary'], colors['primary'], reason: id);
        expect(entry['background'], colors['background'], reason: id);
        expect(entry['corner'], t.corner.name, reason: id);
        expect(entry['events'], t.events.name, reason: id);
      }
      // アプリに入っている着せかえも、ストアと同じ色
      for (final b in builtInThemes) {
        final site = themes.firstWhere((t) => t['id'] == b.id);
        expect(site['primary'], (b.toMap()['colors']! as Map)['primary']);
      }
    });

    test('一覧のアイコンは、アプリのアイコンと同じで、iPhone 用の画像もある', () {
      final icons = (catalog['icons']! as List).cast<Map<String, Object?>>();
      expect(icons.map((i) => i['id']), appIcons.map((i) => i.id));
      expect(icons.map((i) => i['name']), appIcons.map((i) => i.name));
      for (final icon in appIcons) {
        expect(File(icon.asset).existsSync(), isTrue, reason: icon.asset);
        final ios = icon.iosName;
        if (ios == null) continue;
        final dir = 'ios/Runner/Assets.xcassets/$ios.appiconset';
        expect(File('$dir/Contents.json').existsSync(), isTrue, reason: dir);
        expect(File('$dir/$ios.png').existsSync(), isTrue, reason: dir);
      }
      // 別のアイコンを App に入れる Xcode の設定
      expect(
        File('ios/Runner.xcodeproj/project.pbxproj')
            .readAsStringSync()
            .split('INCLUDE_ALL_APPICON_ASSETS = YES')
            .length,
        4,
      );
    });
  });

  group('アプリで着せかえる', () {
    late StreamController<Uri> links;
    late MemoryRepository repo;
    late MemoryAppIconService icons;
    final now = DateTime(2026, 12, 1, 10, 40);

    var pageQueryRemoved = 0;

    Future<void> start(
      WidgetTester tester, {
      bool iconSupported = true,
      Uri? page,
    }) async {
      pageQueryRemoved = 0;
      // 前のテストで読んだストアの見本（アセット）を使い回すと、読み込みが終わらないことがある
      rootBundle.clear();
      tester.view.physicalSize = const Size(1179, 2556);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      links = StreamController<Uri>.broadcast();
      addTearDown(links.close);
      repo = MemoryRepository();
      icons = MemoryAppIconService(isSupported: iconSupported);
      var seq = 0;
      await seedDemoData(repo, now: now, newId: () => 'seed${seq++}');
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            demoModeProvider.overrideWithValue(true),
            clockProvider.overrideWithValue(() => now),
            memoryRepositoryProvider.overrideWithValue(repo),
            storeLinkStreamProvider.overrideWithValue(links.stream),
            demoAppIconServiceProvider.overrideWithValue(icons),
            pageUriProvider.overrideWithValue(page),
            removePageQueryProvider.overrideWithValue(() => pageQueryRemoved++),
          ],
          child: const NeoCalendarApp(),
        ),
      );
      await tester.pumpAndSettle();
    }

    Color appPrimary(WidgetTester tester) =>
        Theme.of(tester.element(find.byType(HomeShell, skipOffstage: false)))
            .colorScheme
            .primary;

    testWidgets('着せかえをオンにして色を選ぶと、アプリ全体の色が変わる', (tester) async {
      await start(tester);
      expect(appPrimary(tester), NeoColors.light.primary);

      // オフのあいだは、選んでいてもいつもの色
      await repo.setAddonConfig(
        themeAddonId,
        const ThemeSettings().select('mono'),
      );
      await tester.pumpAndSettle();
      expect(appPrimary(tester), NeoColors.light.primary);

      await repo.setAddonEnabled(themeAddonId, true);
      await tester.pumpAndSettle();
      expect(appPrimary(tester), const Color(0xFF3C4043));
      expect(
        Theme.of(tester.element(find.byType(HomeShell)))
            .extension<NeoColors>()!
            .outlineEvents,
        isTrue,
      );
    });

    testWidgets('着せかえの画面：色・デザイン・アイコンを選べる', (tester) async {
      await start(tester);
      await repo.setAddonEnabled(themeAddonId, true);
      await tester.pumpAndSettle();
      Navigator.of(
        tester.element(find.byType(HomeShell)),
      ).push(MaterialPageRoute<void>(builder: (_) => const ThemeHomeScreen()));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('theme-mono')));
      await tester.pumpAndSettle();
      expect(appPrimary(tester), const Color(0xFF3C4043));

      await tester.tap(
        find.descendant(
          of: find.byKey(const ValueKey('theme-corner')),
          matching: find.text('まるい'),
        ),
      );
      await tester.pumpAndSettle();
      final neo = Theme.of(tester.element(find.byType(ThemeHomeScreen)))
          .extension<NeoColors>()!;
      expect(neo.cornerScale, CornerStyle.round.scale);

      final night = find.byKey(const ValueKey('app-icon-night'));
      await tester.scrollUntilVisible(
        night,
        200,
        scrollable: find.descendant(
          of: find.byType(ThemeHomeScreen),
          matching: find.byType(Scrollable),
        ),
      );
      await tester.ensureVisible(night);
      await tester.pumpAndSettle();
      await tester.tap(night);
      await tester.pumpAndSettle();
      expect(icons.iosName, 'AppIconNight');
    });

    testWidgets('アイコンを変えられない端末では、アイコンの欄を出さない', (tester) async {
      await start(tester, iconSupported: false);
      Navigator.of(
        tester.element(find.byType(HomeShell)),
      ).push(MaterialPageRoute<void>(builder: (_) => const ThemeHomeScreen()));
      await tester.pumpAndSettle();
      expect(find.text('アプリのアイコン'), findsNothing);
      expect(find.byKey(const ValueKey('app-icon-night')), findsNothing);
    });

    testWidgets('着せかえのリンク → 確認 → 追加すると、その色になりアドオンもオンになる', (tester) async {
      await start(tester);
      // 着せかえのアドオンをオンにしていなくても
      await repo.setAddonEnabled(themeAddonId, false);
      await tester.pumpAndSettle();
      expect((await repo.watchAddonEnabled().first)[themeAddonId], isFalse);
      links.add(Uri.parse('neocalendar://theme/sakura'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('store-theme-name')), findsOneWidget);
      expect(find.text('さくら'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('store-theme-add')));
      await tester.pumpAndSettle();

      expect((await repo.watchAddonEnabled().first)[themeAddonId], isTrue);
      expect(appPrimary(tester), const Color(0xFFD9577F));
      expect(find.text('着せかえ「さくら」が使えるようになりました！'), findsOneWidget);
    });

    testWidgets('Web 版：ストアから ?store=theme/... で開くと、スマホと同じ確認が出て追加できる', (
      tester,
    ) async {
      await start(
        tester,
        page: Uri.parse('https://labcale.web.app/?store=theme%2Fsakura#/'),
      );
      expect(find.byKey(const ValueKey('store-theme-name')), findsOneWidget);
      // 再読み込みでくり返さないように、URL からは消す
      expect(pageQueryRemoved, 1);

      await tester.tap(find.byKey(const ValueKey('store-theme-add')));
      await tester.pumpAndSettle();
      expect((await repo.watchAddonEnabled().first)[themeAddonId], isTrue);
      expect(appPrimary(tester), const Color(0xFFD9577F));
      expect(find.text('着せかえ「さくら」が使えるようになりました！'), findsOneWidget);
    });

    testWidgets('Web 版：ストアのリンクがない URL では、何も出さない', (tester) async {
      await start(tester, page: Uri.parse('https://labcale.web.app/#/'));
      expect(find.byKey(const ValueKey('store-theme-name')), findsNothing);
      expect(pageQueryRemoved, 0);
    });

    test('Web 版のストアのリンクを読む', () {
      StoreLink? read(String url) => parseWebStoreLink(Uri.parse(url));
      expect(
        read('https://x/?store=theme%2Fsakura'),
        const ThemeLink('sakura'),
      );
      expect(read('https://x/?store=theme/sakura'), const ThemeLink('sakura'));
      expect(
        read('https://x/?store=pack/pcr-electrophoresis'),
        const PackLink('pcr-electrophoresis'),
      );
      expect(
        read('https://x/?store=addon/auto_shift'),
        const AddonLink('auto_shift'),
      );
      // アイコンの変更はスマホだけ。形のおかしいものは受け付けない
      expect(read('https://x/?store=icon/night'), isNull);
      expect(read('https://x/?store=theme/../x'), isNull);
      expect(read('https://x/?store=theme/a/b'), isNull);
      expect(read('https://x/?store=other/sakura'), isNull);
      expect(read('https://x/?store='), isNull);
      expect(read('https://x/'), isNull);
    });

    testWidgets('ない着せかえのリンクは、見つからないと出す', (tester) async {
      await start(tester);
      links.add(Uri.parse('neocalendar://theme/no-such-theme'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('store-theme-error')), findsOneWidget);
      expect(find.text('着せかえが見つかりませんでした'), findsOneWidget);
    });

    testWidgets('アイコンのリンク → このアイコンにする', (tester) async {
      await start(tester);
      links.add(Uri.parse('neocalendar://icon/sakura'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('store-icon-set')));
      await tester.pumpAndSettle();
      expect(icons.iosName, 'AppIconSakura');
      expect(find.text('アイコンを「さくら」にしました'), findsOneWidget);

      // アプリにないアイコンは、アプリの更新を案内する
      links.add(Uri.parse('neocalendar://icon/future-icon'));
      await tester.pumpAndSettle();
      expect(find.text('このアイコンは、アプリを最新にすると使えます'), findsOneWidget);
    });

    testWidgets('アイコンを変えられない端末では、そう伝える', (tester) async {
      await start(tester, iconSupported: false);
      links.add(Uri.parse('neocalendar://icon/sakura'));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('store-icon-unsupported')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('store-icon-set')), findsNothing);
    });
  });
}
