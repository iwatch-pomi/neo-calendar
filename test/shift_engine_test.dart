import 'package:flutter_test/flutter_test.dart';
import 'package:neo_calendar/data/models.dart';
import 'package:neo_calendar/features/scheduler/shift_engine.dart';

DateTime t(int h, [int m = 0]) => DateTime(2026, 12, 1, h, m);

Block b(
  String id,
  DateTime s,
  DateTime e, {
  BlockKind kind = BlockKind.flex,
  BlockStatus status = BlockStatus.planned,
}) => Block(id: id, title: id, start: s, end: e, kind: kind, status: status);

Map<String, Block> byId(List<Block> l) => {for (final x in l) x.id: x};

void main() {
  final dayEnd = DateTime(2026, 12, 2);

  group('ShiftEngine.shift', () {
    test('以降のflex予定をまとめて15分後ろにずらし、fixedは動かさない', () {
      final blocks = [
        b('mail', t(10), t(10, 30)),
        b('report', t(11), t(12)),
        b('meeting', t(14), t(15), kind: BlockKind.fixed),
      ];
      final r = ShiftEngine.shift(
        blocks,
        from: t(9, 50),
        delta: const Duration(minutes: 15),
        dayEnd: dayEnd,
      );
      final m = byId(r.moved);
      expect(m['mail']!.start, t(10, 15));
      expect(m['mail']!.end, t(10, 45));
      expect(m['report']!.start, t(11, 15));
      expect(m.containsKey('meeting'), isFalse);
      expect(r.overflow, isEmpty);
    });

    test('fixed予定にぶつかるflexは、その後ろの空き時間へ回り込む', () {
      final blocks = [
        b('exp', t(13), t(13, 50)),
        b('meeting', t(14), t(15), kind: BlockKind.fixed),
      ];
      final r = ShiftEngine.shift(
        blocks,
        from: t(12),
        delta: const Duration(minutes: 15),
        dayEnd: dayEnd,
      );
      // 13:15-14:05 は会議に重なるため 15:00 開始へ
      expect(byId(r.moved)['exp']!.start, t(15));
      expect(byId(r.moved)['exp']!.end, t(15, 50));
    });

    test('回り込んだflexの後続は順番を保ち、重ならない', () {
      final blocks = [
        b('a', t(13), t(13, 50)),
        b('b', t(14, 0), t(14, 30), kind: BlockKind.fixed),
        b('c', t(15), t(15, 30)),
      ];
      final r = ShiftEngine.shift(
        blocks,
        from: t(12),
        delta: const Duration(minutes: 15),
        dayEnd: dayEnd,
      );
      final m = byId(r.moved);
      expect(m['a']!.start, t(14, 30));
      expect(m['a']!.end, t(15, 20));
      // c は 15:15 に行きたいが a と重なるので a の直後
      expect(m['c']!.start, t(15, 20));
    });

    test('進行中のflex予定は終了を延ばし、後続はその後に並ぶ', () {
      final blocks = [
        b('writing', t(10), t(11)),
        b('mail', t(11), t(11, 30)),
      ];
      final r = ShiftEngine.shift(
        blocks,
        from: t(10, 50),
        delta: const Duration(minutes: 15),
        dayEnd: dayEnd,
      );
      final m = byId(r.moved);
      expect(m['writing']!.start, t(10));
      expect(m['writing']!.end, t(11, 15));
      expect(m['mail']!.start, t(11, 15));
    });

    test('extendCurrent=false なら進行中の予定は延ばさない', () {
      final blocks = [b('writing', t(10), t(11)), b('mail', t(11), t(11, 30))];
      final r = ShiftEngine.shift(
        blocks,
        from: t(10, 50),
        delta: const Duration(minutes: 15),
        dayEnd: dayEnd,
        extendCurrent: false,
      );
      final m = byId(r.moved);
      expect(m.containsKey('writing'), isFalse);
      expect(m['mail']!.start, t(11, 15));
    });

    test('完了済みの予定は動かさない', () {
      final blocks = [
        b('done', t(11), t(11, 30), status: BlockStatus.done),
        b('todo', t(12), t(12, 30)),
      ];
      final r = ShiftEngine.shift(
        blocks,
        from: t(10),
        delta: const Duration(minutes: 30),
        dayEnd: dayEnd,
      );
      expect(byId(r.moved).keys, ['todo']);
    });

    test('日の終わりを超える予定はoverflowとして返す', () {
      final blocks = [
        b('late', t(23), t(23, 50)),
        b('fixedLate', t(21), t(22), kind: BlockKind.fixed),
      ];
      final r = ShiftEngine.shift(
        blocks,
        from: t(20),
        delta: const Duration(minutes: 15),
        dayEnd: dayEnd,
      );
      expect(r.moved, isEmpty);
      expect(r.overflow.map((x) => x.id), ['late']);
      // overflow には元の状態が入る
      expect(r.overflow.single.start, t(23));
    });

    test('連続する複数のfixed予定をまとめて飛び越える', () {
      final blocks = [
        b('task', t(9, 30), t(10)),
        b('m1', t(9, 45), t(10, 30), kind: BlockKind.fixed),
        b('m2', t(10, 30), t(11), kind: BlockKind.fixed),
      ];
      final r = ShiftEngine.shift(
        blocks,
        from: t(9),
        delta: const Duration(minutes: 15),
        dayEnd: dayEnd,
      );
      expect(byId(r.moved)['task']!.start, t(11));
    });

    test('delta が0以下なら何もしない', () {
      final r = ShiftEngine.shift(
        [b('a', t(10), t(11))],
        from: t(9),
        delta: Duration.zero,
        dayEnd: dayEnd,
      );
      expect(r.isEmpty, isTrue);
    });
  });

  group('ShiftEngine.findNextSlot', () {
    test('予定の隙間に入る最初の時刻を返す', () {
      final blocks = [
        b('a', t(9), t(10)),
        b('b', t(10, 15), t(11), kind: BlockKind.fixed),
        b('c', t(11, 30), t(12)),
      ];
      expect(
        ShiftEngine.findNextSlot(
          blocks,
          from: t(9),
          duration: const Duration(minutes: 30),
          dayEnd: dayEnd,
        ),
        t(11),
      );
      expect(
        ShiftEngine.findNextSlot(
          blocks,
          from: t(9),
          duration: const Duration(minutes: 15),
          dayEnd: dayEnd,
        ),
        t(10),
      );
    });

    test('完了済み予定の時間は空きとみなす', () {
      final blocks = [b('a', t(9), t(10), status: BlockStatus.done)];
      expect(
        ShiftEngine.findNextSlot(
          blocks,
          from: t(9),
          duration: const Duration(minutes: 30),
          dayEnd: dayEnd,
        ),
        t(9),
      );
    });

    test('その日に入らなければnull', () {
      expect(
        ShiftEngine.findNextSlot(
          [b('a', t(22), t(24 - 1, 59))],
          from: t(22),
          duration: const Duration(hours: 1),
          dayEnd: dayEnd,
        ),
        isNull,
      );
    });
  });
}
