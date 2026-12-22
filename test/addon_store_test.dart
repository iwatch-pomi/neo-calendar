import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:neo_calendar/app.dart';
import 'package:neo_calendar/core/theme.dart';
import 'package:neo_calendar/data/demo_seed.dart';
import 'package:neo_calendar/data/memory_repository.dart';
import 'package:neo_calendar/data/models.dart';
import 'package:neo_calendar/data/providers.dart';
import 'package:neo_calendar/features/addons/addon_registry.dart';
import 'package:neo_calendar/features/addons/addon_request_screen.dart';
import 'package:neo_calendar/features/addons/addons_screen.dart';
import 'package:neo_calendar/features/addons/theme/theme_addon.dart';
import 'package:neo_calendar/features/addons/plan_pack/plan_pack_addon.dart';
import 'package:neo_calendar/features/addons/store/store_links.dart';
import 'package:neo_calendar/features/addons/store/store_pack_service.dart';

Map<String, Object?> _item(
  String title, {
  int offset = 0,
  int duration = 30,
  String kind = 'flex',
}) => {
  'title': title,
  'offsetMin': offset,
  'durationMin': duration,
  'kind': kind,
};

void main() {
  setUpAll(() => initializeDateFormatting('ja'));

  group('ストアのリンク', () {
    test('neocalendar://addon・pack・theme・icon/<id> だけを読む', () {
      expect(
        parseStoreLink(Uri.parse('neocalendar://addon/google_calendar')),
        const AddonLink('google_calendar'),
      );
      expect(
        parseStoreLink(Uri.parse('neocalendar://pack/pcr-electrophoresis')),
        const PackLink('pcr-electrophoresis'),
      );
      expect(
        parseStoreLink(Uri.parse('neocalendar://theme/sakura')),
        const ThemeLink('sakura'),
      );
      expect(
        parseStoreLink(Uri.parse('neocalendar://icon/night')),
        const IconLink('night'),
      );
      expect(
        parseStoreLink(Uri.parse('neocalendar:///pack/morning-routine')),
        const PackLink('morning-routine'),
      );
      for (final bad in [
        'https://example.com/pack/a',
        'neocalendar://pack',
        'neocalendar://pack/a/b',
        'neocalendar://sticker/a',
        'neocalendar://pack/..',
        'neocalendar://pack/A_B',
        'neocalendar://pack/${'a' * 41}',
        'com.googleusercontent.apps.x:/oauth',
      ]) {
        expect(parseStoreLink(Uri.parse(bad)), isNull, reason: bad);
      }
    });
  });

  group('予定パックの取り込み', () {
    test('正しいパックは時間順にそろえ、新しい ID を付ける', () {
      final pack = parseStorePack({
        'name': ' 実験の日 ',
        'items': [
          _item('電気泳動', offset: 120, duration: 40),
          _item('準備', duration: 20),
          _item('サイクラー', offset: 30, duration: 90, kind: 'fixed'),
        ],
      }, newId: 'new1');
      expect(pack.id, 'new1');
      expect(pack.name, '実験の日');
      expect(pack.items.map((i) => i.title), ['準備', 'サイクラー', '電気泳動']);
      expect(pack.items[1].kind, BlockKind.fixed);
      expect(pack.items[0].kind, BlockKind.flex);
    });

    test('壊れた・大きすぎるパックは取り込まない', () {
      final bad = <Object?>[
        null,
        'text',
        {'name': 'x'},
        {
          'name': '',
          'items': [_item('a')],
        },
        {
          'name': 'あ' * 41,
          'items': [_item('a')],
        },
        {'name': 'x', 'items': <Object?>[]},
        {'name': 'x', 'items': List.generate(31, (i) => _item('a$i'))},
        {
          'name': 'x',
          'items': [_item('あ' * 61)],
        },
        {
          'name': 'x',
          'items': [_item('a', offset: -1)],
        },
        {
          'name': 'x',
          'items': [_item('a', offset: 1441)],
        },
        {
          'name': 'x',
          'items': [_item('a', duration: 4)],
        },
        {
          'name': 'x',
          'items': [_item('a', duration: 721)],
        },
        {
          'name': 'x',
          'items': [_item('a', kind: 'todo')],
        },
        {
          'name': 'x',
          'items': [
            {'title': 'a', 'offsetMin': '0', 'durationMin': 30},
          ],
        },
      ];
      for (final json in bad) {
        expect(
          () => parseStorePack(json, newId: 'n'),
          throwsA(isA<StorePackException>()),
          reason: '$json',
        );
      }
    });

    test('ストアの URL の /packs/<id>.json だけを読む', () async {
      final asked = <Uri>[];
      final source = HttpStorePackSource(
        baseUrl: 'https://store.example',
        client: MockClient((req) async {
          asked.add(req.url);
          if (req.url.path == '/packs/morning.json') {
            return http.Response.bytes(
              utf8.encode(
                jsonEncode({
                  'name': '朝',
                  'items': [_item('朝食')],
                }),
              ),
              200,
            );
          }
          if (req.url.path == '/packs/big.json') {
            return http.Response('x' * (70 * 1024), 200);
          }
          return http.Response('not found', 404);
        }),
      );
      final json = await source.fetch('morning');
      expect(parseStorePack(json, newId: 'n').name, '朝');
      expect(
        asked.single.toString(),
        'https://store.example/packs/morning.json',
      );

      await expectLater(
        source.fetch('missing'),
        throwsA(
          isA<StorePackException>().having(
            (e) => e.message,
            'message',
            contains('見つかりません'),
          ),
        ),
      );
      await expectLater(
        source.fetch('big'),
        throwsA(isA<StorePackException>()),
      );
      // ID に URL やパスを入れても、外へは読みに行かない
      asked.clear();
      await expectLater(
        source.fetch('../secret'),
        throwsA(isA<StorePackException>()),
      );
      expect(asked, isEmpty);
    });
  });

  group('ストアのサイト（store/public）', () {
    final catalog = jsonDecode(
      File('store/public/catalog.json').readAsStringSync(),
    ) as Map<String, Object?>;

    test('アドオンの紹介は、アプリのアドオンと同じ内容', () {
      final addons = (catalog['addons']! as List).cast<Map<String, Object?>>();
      expect(addons.map((a) => a['id']), addonRegistry.map((a) => a.id));
      for (final (i, a) in addonRegistry.indexed) {
        final site = addons[i];
        expect(site['name'], a.name, reason: a.id);
        expect(site['tagline'], a.tagline, reason: a.id);
        expect(site['description'], a.description, reason: a.id);
        final previews = (site['previews']! as List)
            .cast<Map<String, Object?>>();
        expect(
          previews.map((p) => p['img']),
          a.previews.map((p) => 'img/${p.asset.split('/').last}'),
          reason: a.id,
        );
        expect(
          previews.map((p) => p['caption']),
          a.previews.map((p) => p.caption),
          reason: a.id,
        );
        for (final p in a.previews) {
          expect(File(p.asset).existsSync(), isTrue, reason: p.asset);
        }
      }
    });

    test('一覧の予定パックは、どれもアプリで取り込める', () {
      final packs = (catalog['packs']! as List).cast<Map<String, Object?>>();
      expect(packs, isNotEmpty);
      final files = Directory('store/public/packs')
          .listSync()
          .whereType<File>()
          .map((f) => f.uri.pathSegments.last.replaceAll('.json', ''))
          .toSet();
      expect(packs.map((p) => p['id']).toSet(), files);
      for (final p in packs) {
        final id = p['id']! as String;
        expect(isValidStoreId(id), isTrue, reason: id);
        final pack = parseStorePack(
          jsonDecode(File('store/public/packs/$id.json').readAsStringSync()),
          newId: 'n',
        );
        expect(p['name'], pack.name, reason: id);
        expect(p['itemCount'], pack.items.length, reason: id);
        expect(p['spanMin'], pack.span.inMinutes, reason: id);
      }
    });
  });

  group('リンクからアプリを開く', () {
    late StreamController<Uri> links;
    late MemoryRepository repo;
    final now = DateTime(2026, 12, 1, 10, 40);

    Future<void> start(WidgetTester tester) async {
      tester.view.physicalSize = const Size(1179, 2556);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      links = StreamController<Uri>.broadcast();
      addTearDown(links.close);
      repo = MemoryRepository();
      var seq = 0;
      await seedDemoData(repo, now: now, newId: () => 'seed${seq++}');
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            demoModeProvider.overrideWithValue(true),
            clockProvider.overrideWithValue(() => now),
            memoryRepositoryProvider.overrideWithValue(repo),
            storeLinkStreamProvider.overrideWithValue(links.stream),
          ],
          child: const NeoCalendarApp(),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('パックのリンク → 確認 → 追加すると、予定パックに入りアドオンもオンになる', (tester) async {
      await start(tester);
      await repo.setAddonEnabled(PlanPackAddon.addonId, false);
      final before = (await repo.watchPlanPacks().first).length;

      links.add(Uri.parse('neocalendar://pack/pcr-electrophoresis'));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('store-pack-name')), findsOneWidget);
      expect(find.text('実験の日（PCR → 電気泳動）'), findsOneWidget);
      expect(find.text('サーマルサイクラー稼働'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('store-pack-add')));
      await tester.pumpAndSettle();

      final packs = await repo.watchPlanPacks().first;
      expect(packs, hasLength(before + 1));
      final added = packs.firstWhere((p) => p.name == '実験の日（PCR → 電気泳動）');
      expect(added.items, hasLength(6));
      expect(
        (await repo.watchAddonEnabled().first)[PlanPackAddon.addonId],
        isTrue,
      );
      // 追加したあとは予定パックの画面へ
      expect(find.byType(PlanPackHomeScreen), findsOneWidget);
    });

    testWidgets('ないパックのリンクは、見つからないと出す', (tester) async {
      await start(tester);
      links.add(Uri.parse('neocalendar://pack/no-such-pack'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('store-pack-error')), findsOneWidget);
      expect(find.byKey(const ValueKey('store-pack-add')), findsNothing);
    });

    testWidgets('アドオンのリンク → プレビューの画面が開く', (tester) async {
      await start(tester);
      links.add(Uri.parse('neocalendar://addon/culture'));
      await tester.pumpAndSettle();
      final screen = tester.widget<AddonPreviewScreen>(
        find.byType(AddonPreviewScreen),
      );
      expect(screen.addon.id, 'culture');

      // 知らないアドオンは、アプリの更新を案内する
      Navigator.of(tester.element(find.byType(AddonPreviewScreen))).pop();
      await tester.pumpAndSettle();
      links.add(Uri.parse('neocalendar://addon/future_addon'));
      await tester.pumpAndSettle();
      expect(find.text('このアドオンは、アプリを最新にすると使えます'), findsOneWidget);
    });
  });

  group('ストアへの入口', () {
    Future<void> show(WidgetTester tester, Widget screen, String url) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            demoModeProvider.overrideWithValue(true),
            addonStoreUrlProvider.overrideWithValue(url),
          ],
          child: MaterialApp(theme: buildTheme(), home: screen),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('ストアの URL があるときだけ「アドオンストアを見る」を出す', (tester) async {
      await show(tester, const AddonRequestScreen(), 'https://store.example');
      expect(find.byKey(const ValueKey('addon-store-open')), findsOneWidget);
      // 要望のフォームはそのまま下にある
      expect(find.byKey(const ValueKey('addon-request-title')), findsOneWidget);

      await show(tester, const AddonRequestScreen(), '');
      expect(find.byKey(const ValueKey('addon-store-open')), findsNothing);
    });

    testWidgets('アドオン一覧の右上に「ストア」を出す（ストアの URL があるときだけ）', (tester) async {
      await show(tester, const AddonsScreen(), 'https://store.example');
      final store = find.byKey(const ValueKey('addons-store'));
      expect(store, findsOneWidget);
      // 見出し「アドオン」と同じ高さの、右側
      final title = tester.getRect(find.text('アドオン').first);
      final button = tester.getRect(store);
      expect(button.left, greaterThan(title.right));
      expect(button.top, lessThan(title.bottom));

      await show(tester, const AddonsScreen(), '');
      expect(find.byKey(const ValueKey('addons-store')), findsNothing);
    });

    testWidgets('着せかえの画面に「ストアで探す」と、色の下の案内を出す', (tester) async {
      await show(tester, const ThemeHomeScreen(), 'https://store.example');
      expect(find.byKey(const ValueKey('theme-store')), findsOneWidget);
      expect(find.byKey(const ValueKey('theme-store-banner')), findsOneWidget);

      await show(tester, const ThemeHomeScreen(), '');
      expect(find.byKey(const ValueKey('theme-store')), findsNothing);
      expect(find.byKey(const ValueKey('theme-store-banner')), findsNothing);
    });

    testWidgets('予定パックの画面に「ストアで探す」を出す', (tester) async {
      await show(tester, const PlanPackHomeScreen(), 'https://store.example');
      expect(find.byKey(const ValueKey('plan-pack-store')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('plan-pack-store-banner')),
        findsOneWidget,
      );

      await show(tester, const PlanPackHomeScreen(), '');
      expect(find.byKey(const ValueKey('plan-pack-store')), findsNothing);
      expect(
        find.byKey(const ValueKey('plan-pack-store-banner')),
        findsNothing,
      );
    });
  });
}
