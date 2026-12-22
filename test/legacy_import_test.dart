import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:neo_calendar/core/file_pick/picked_file.dart';
import 'package:neo_calendar/core/theme.dart';
import 'package:neo_calendar/data/memory_repository.dart';
import 'package:neo_calendar/data/models.dart';
import 'package:neo_calendar/data/providers.dart';
import 'package:neo_calendar/features/addons/culture/culture_logic.dart';
import 'package:neo_calendar/features/import/import_screen.dart';
import 'package:neo_calendar/features/import/legacy_import.dart';

/// 旧ラボカレの書き出し（test/fixtures は、旧ラボカレの書き出しの処理でデモのデータから作ったもの）。
String fixture(String name) => File('test/fixtures/$name').readAsStringSync();

void main() {
  final now = DateTime(2026, 12, 1, 10, 40);
  setUpAll(() => initializeDateFormatting('ja'));

  group('旧ラボカレの .json', () {
    late ImportBundle b;
    setUp(
      () => b = parseImportFile(
        'labocale-2026-12-01.json',
        fixture('labocale-sample.json'),
        now: now,
      ),
    );

    test('予定・ToDo・テンプレート・培地の記録を読める', () {
      expect(b.source, ImportSource.legacyJson);
      expect(b.blocks, hasLength(13));
      expect(b.todos, hasLength(4));
      expect(b.packs, hasLength(3));
      expect(b.cultures, hasLength(2));
      expect(b.skipped, 0);
    });

    test('予定：日時・状態・種類・実験のまとまりと色', () {
      final pre = b.blocks.firstWhere((x) => x.id == 'legacy_guest-task-pre');
      expect(pre.title, '前培養（LB液体）');
      expect(pre.start, DateTime.parse('2026-11-30T09:00:00Z').toLocal());
      expect(pre.status, BlockStatus.done);
      // 実験操作はずらせる、待機・培養はずらせない
      expect(pre.kind, BlockKind.flex);
      expect(
        b.blocks.where((x) => x.note.contains('種別：培養時間')),
        everyElement(
          isA<Block>().having((x) => x.kind, 'kind', BlockKind.fixed),
        ),
      );
      expect(pre.groupId, startsWith('legacy_exp_'));
      expect(pre.colorValue, isNotNull);
      expect(pre.note, contains('実験：'));
      // 失敗した予定は、タイトルに（失敗）を付けて完了にする
      final failed = b.blocks.where((x) => x.title.endsWith('（失敗）')).toList();
      expect(failed, hasLength(1));
      expect(failed.single.status, BlockStatus.done);
    });

    test('テンプレート：ステップを開始からの時間に並べる', () {
      for (final p in b.packs) {
        expect(p.id, startsWith('legacy_'));
        expect(p.items.first.offsetMin, greaterThanOrEqualTo(0));
        for (var i = 1; i < p.items.length; i++) {
          final prev = p.items[i - 1];
          expect(
            p.items[i].offsetMin,
            greaterThanOrEqualTo(prev.offsetMin + prev.durationMin),
          );
        }
      }
    });

    test('培地：継代元でつないだ系統になり、期限が過ぎたものは予定を作らない', () {
      final ecoli = b.cultures.firstWhere((l) => l.id == 'legacy_m1');
      expect(ecoli.name, 'E. coli DH5α');
      expect(ecoli.nodes, hasLength(3));
      CultureNode node(String id) => ecoli.node('legacy_$id')!;
      expect(node('m1').status, CultureNodeStatus.passaged);
      expect(node('m1').passagedAt, DateTime(2026, 11, 27, 9));
      expect(node('m2').status, CultureNodeStatus.active);
      expect(node('m2').parentId, 'legacy_m1');
      expect(node('m2').nextPassageAt, DateTime(2026, 12, 4, 9));
      expect(node('m3').status, CultureNodeStatus.discarded);
      expect(node('m1').memo, contains('元株'));
      expect(passageBlocks(ecoli), hasLength(1));

      final old = b.cultures.firstWhere((l) => l.id == 'legacy_m4');
      expect(old.nodes.single.status, CultureNodeStatus.stored);
      expect(passageBlocks(old), isEmpty);
    });
  });

  test('旧ラボカレの .ics：.json と同じ ID・状態・種類になる', () {
    final json = parseImportFile(
      'a.json',
      fixture('labocale-sample.json'),
      now: now,
    );
    final ics = parseImportFile(
      'labocale-2026-12-01.ics',
      fixture('labocale-sample.ics'),
      now: now,
    );
    expect(ics.source, ImportSource.legacyIcs);
    expect(ics.todos, isEmpty);
    final byId = {for (final x in json.blocks) x.id: x};
    expect(ics.blocks.map((x) => x.id).toSet(), byId.keys.toSet());
    for (final x in ics.blocks) {
      final j = byId[x.id]!;
      expect(x.title, j.title, reason: x.id);
      expect(x.start, j.start);
      expect(x.end, j.end);
      expect(x.status, j.status, reason: x.id);
      expect(x.kind, j.kind, reason: x.id);
    }
  });

  test('ほかのカレンダーの .ics も読める（折り返し・エスケープ・終日は飛ばす）', () {
    const text =
        'BEGIN:VCALENDAR\r\n'
        'PRODID:-//Google Inc//Google Calendar 70.9054//EN\r\n'
        'BEGIN:VEVENT\r\n'
        'UID:abc123@google.com\r\n'
        'DTSTART;TZID=Asia/Tokyo:20261203T130000\r\n'
        'DTEND;TZID=Asia/Tokyo:20261203T143000\r\n'
        'SUMMARY:ゼミ\\, 発表\r\n'
        'DESCRIPTION:1行目\\n2行\r\n'
        ' 目\r\n'
        'END:VEVENT\r\n'
        'BEGIN:VEVENT\r\n'
        'UID:allday\r\n'
        'DTSTART;VALUE=DATE:20261205\r\n'
        'DTEND;VALUE=DATE:20261206\r\n'
        'SUMMARY:休み\r\n'
        'END:VEVENT\r\n'
        'BEGIN:VEVENT\r\n'
        'DTSTART:20261204T010000Z\r\n'
        'DURATION:PT45M\r\n'
        'SUMMARY:UIDなし\r\n'
        'END:VEVENT\r\n'
        'END:VCALENDAR\r\n';
    final b = parseImportFile('basic.ics', text, now: now);
    expect(b.source, ImportSource.ics);
    expect(b.blocks, hasLength(2));
    expect(b.skipped, 1);
    final seminar = b.blocks.first;
    expect(seminar.title, 'ゼミ, 発表');
    expect(seminar.note, '1行目\n2行目');
    expect(seminar.start, DateTime(2026, 12, 3, 13));
    expect(seminar.end, DateTime(2026, 12, 3, 14, 30));
    expect(seminar.kind, BlockKind.fixed);
    expect(seminar.id, startsWith('ics_'));
    // 同じファイルなら同じ ID（2回取り込んでも増えない）
    expect(
      parseImportFile('basic.ics', text, now: now).blocks.first.id,
      seminar.id,
    );
    final noUid = b.blocks.last;
    expect(noUid.end.difference(noUid.start), const Duration(minutes: 45));
  });

  test('読めないファイルは、理由を伝える', () {
    expect(
      () => parseImportFile('memo.txt', 'hello', now: now),
      throwsA(isA<ImportFormatException>()),
    );
    expect(
      () => parseImportFile('x.json', '{"format":"other"}', now: now),
      throwsA(
        isA<ImportFormatException>().having(
          (e) => e.message,
          'message',
          contains('すべて（.json）'),
        ),
      ),
    );
    expect(
      () => parseImportFile('x.json', '{"format":"labocale-backup",', now: now),
      throwsA(isA<ImportFormatException>()),
    );
    expect(
      () => parseImportFile(
        'x.json',
        '{"format":"labocale-backup","version":2,"data":{}}',
        now: now,
      ),
      throwsA(isA<ImportFormatException>()),
    );
  });

  test('取り込むと保存され、2回取り込んでも増えない', () async {
    final repo = MemoryRepository();
    final b = parseImportFile(
      'a.json',
      fixture('labocale-sample.json'),
      now: now,
    );
    final progress = <double>[];
    await runImport(repo, b, onProgress: progress.add);
    expect(progress.last, 1.0);

    Future<List<Block>> all() =>
        repo.getBlocks(DateTime(2026), DateTime(2027, 12));
    final blocks = await all();
    expect(blocks.where((x) => x.id.startsWith('legacy_')), hasLength(13));
    expect(await repo.getTodos(), hasLength(4));
    expect(await repo.watchPlanPacks().first, hasLength(3));
    expect(await repo.watchCultures().first, hasLength(2));
    // 培養中のものは、次回の継代がカレンダーに入る
    final passage = blocks.where((x) => x.addonId == cultureAddonId).toList();
    expect(passage, hasLength(1));
    expect(passage.single.start, DateTime(2026, 12, 4, 9));
    final enabled = await repo.watchAddonEnabled().first;
    expect(enabled['plan_pack'], isTrue);
    expect(enabled[cultureAddonId], isTrue);

    await runImport(repo, b);
    expect(await all(), hasLength(blocks.length));
    expect(await repo.getTodos(), hasLength(4));
    expect(await repo.watchPlanPacks().first, hasLength(3));
  });

  group('引き継ぎの画面', () {
    Future<MemoryRepository> pump(
      WidgetTester tester, {
      Future<PickedTextFile?> Function()? picker,
    }) async {
      tester.view.physicalSize = const Size(1179, 2556);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final repo = MemoryRepository();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            demoModeProvider.overrideWithValue(true),
            clockProvider.overrideWithValue(() => now),
            memoryRepositoryProvider.overrideWithValue(repo),
            importFilePickerProvider.overrideWithValue(picker),
          ],
          child: MaterialApp(theme: buildTheme(), home: const ImportScreen()),
        ),
      );
      await tester.pumpAndSettle();
      return repo;
    }

    testWidgets('ファイルを選ぶ → 件数を確かめる → 取り込む → 引き継ぎました！', (tester) async {
      final text = fixture('labocale-sample.json');
      final repo = await pump(
        tester,
        picker: () async =>
            PickedTextFile(name: 'labocale-2026-12-01.json', text: text),
      );
      await tester.tap(find.byKey(const ValueKey('import-pick')));
      await tester.pumpAndSettle();
      expect(find.text('labocale-2026-12-01.json'), findsOneWidget);
      expect(find.text('13件'), findsOneWidget);
      expect(find.text('4件'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('import-run')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('import-done')), findsOneWidget);
      expect(await repo.getTodos(), hasLength(4));
    });

    testWidgets('読めないファイルを選ぶと、理由が出る', (tester) async {
      await pump(
        tester,
        picker: () async =>
            const PickedTextFile(name: 'memo.txt', text: 'hello'),
      );
      await tester.tap(find.byKey(const ValueKey('import-pick')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('import-error')), findsOneWidget);
      expect(find.byKey(const ValueKey('import-run')), findsNothing);
    });

    testWidgets('スマホのアプリでは、Web 版で取り込むよう案内する', (tester) async {
      await pump(tester);
      expect(find.byKey(const ValueKey('import-pick')), findsNothing);
      expect(find.byKey(const ValueKey('import-web-only')), findsOneWidget);
    });
  });
}
