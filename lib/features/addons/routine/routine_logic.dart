import '../../../core/event_tint.dart';
import '../../../core/time_utils.dart';
import '../../../data/change_set.dart';
import '../../../data/models.dart';

/// アドオン「ルーティン」の ID（このアドオンが作る予定の addonId）。
const routineAddonId = 'routine';

/// ルーティンの予定を、今日から何日先まで作っておくか。
/// 足りなくなった分は、アプリを開いたときに足す。
const routineHorizonDays = 56;

/// 曜日の名前（月曜始まり。インデックス＋1 が DateTime.weekday）。
const weekdayLabels = ['月', '火', '水', '木', '金', '土', '日'];

String _date(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

DateTime? _parseDate(Object? v) {
  final d = v is String ? DateTime.tryParse(v) : null;
  return d == null ? null : dateOnly(d);
}

/// 曜日ごとにくり返す予定（時間割の1コマなど）。
class Routine {
  const Routine({
    required this.id,
    required this.title,
    required this.weekdays,
    required this.startMin,
    required this.endMin,
    required this.startDate,
    this.kind = BlockKind.fixed,
    this.tint = EventTint.standard,
    this.strength = TintStrength.normal,
    this.endDate,
    this.note = '',
    this.generatedUntil,
    this.notifyOffsets,
  });

  final String id;
  final String title;

  /// くり返す曜日（DateTime.monday〜DateTime.sunday）。
  final Set<int> weekdays;

  /// 開始・終了の時刻（0時からの分）。
  final int startMin;
  final int endMin;
  final BlockKind kind;
  final EventTint tint;
  final TintStrength strength;

  /// くり返す期間（学期など）。終わりがなければ null。
  final DateTime startDate;
  final DateTime? endDate;
  final String note;

  /// この日（を含む）まで、カレンダーに予定を作ってある。
  final DateTime? generatedUntil;

  /// このルーティンの予定の通知（null なら「ルーティンの予定」の設定に従う、空なら通知しない）。
  final List<int>? notifyOffsets;

  /// このルーティンの予定に付ける groupId。
  String get groupId => 'routine:$id';

  /// 予定に付ける色（いつもの色・ふつうなら null）。
  int? get colorValue => BlockTint(tint, strength).value;

  Duration get duration => Duration(minutes: endMin - startMin);

  /// [day] にこのルーティンの予定があるか。
  bool occursOn(DateTime day) {
    final d = dateOnly(day);
    return weekdays.contains(d.weekday) &&
        !d.isBefore(startDate) &&
        (endDate == null || !d.isAfter(endDate!));
  }

  /// [day] のこのルーティンの予定。
  Block blockOn(DateTime day) {
    final d = dateOnly(day);
    final start = d.add(Duration(minutes: startMin));
    return Block(
      id: routineBlockId(id, d),
      title: title,
      start: start,
      end: d.add(Duration(minutes: endMin)),
      kind: kind,
      addonId: routineAddonId,
      groupId: groupId,
      colorValue: colorValue,
      note: note,
      notifyOffsets: notifyOffsets,
    );
  }

  Routine copyWith({
    String? title,
    Set<int>? weekdays,
    int? startMin,
    int? endMin,
    BlockKind? kind,
    EventTint? tint,
    TintStrength? strength,
    DateTime? startDate,
    DateTime? endDate,
    bool clearEndDate = false,
    String? note,
    DateTime? generatedUntil,
    List<int>? notifyOffsets,
    bool clearNotifyOffsets = false,
  }) => Routine(
    id: id,
    title: title ?? this.title,
    weekdays: weekdays ?? this.weekdays,
    startMin: startMin ?? this.startMin,
    endMin: endMin ?? this.endMin,
    kind: kind ?? this.kind,
    tint: tint ?? this.tint,
    strength: strength ?? this.strength,
    startDate: startDate ?? this.startDate,
    endDate: clearEndDate ? null : (endDate ?? this.endDate),
    note: note ?? this.note,
    generatedUntil: generatedUntil ?? this.generatedUntil,
    notifyOffsets: clearNotifyOffsets
        ? null
        : (notifyOffsets ?? this.notifyOffsets),
  );

  Map<String, Object?> toMap() => {
    'id': id,
    'title': title,
    'weekdays': (weekdays.toList()..sort()),
    'startMin': startMin,
    'endMin': endMin,
    'kind': kind.name,
    'tint': tint.name,
    'strength': strength.name,
    'startDate': _date(startDate),
    'endDate': endDate == null ? null : _date(endDate!),
    'note': note,
    'generatedUntil': generatedUntil == null ? null : _date(generatedUntil!),
    'notifyOffsets': notifyOffsets,
  };

  /// 設定から読む。壊れたデータなら null。
  static Routine? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final m = Map<String, Object?>.from(raw);
    final id = m['id'];
    final start = (m['startMin'] as num?)?.toInt();
    final end = (m['endMin'] as num?)?.toInt();
    final startDate = _parseDate(m['startDate']);
    if (id is! String || start == null || end == null || startDate == null) {
      return null;
    }
    final weekdays = {
      for (final w in (m['weekdays'] as List?) ?? const [])
        if (w is num && w >= 1 && w <= 7) w.toInt(),
    };
    if (weekdays.isEmpty || end <= start || start < 0 || end > 24 * 60) {
      return null;
    }
    return Routine(
      id: id,
      title: (m['title'] as String?) ?? '',
      weekdays: weekdays,
      startMin: start,
      endMin: end,
      kind:
          BlockKind.values.where((k) => k.name == m['kind']).firstOrNull ??
          BlockKind.fixed,
      tint: EventTint.byName(m['tint']),
      strength: TintStrength.byName(m['strength']),
      startDate: startDate,
      endDate: _parseDate(m['endDate']),
      note: (m['note'] as String?) ?? '',
      generatedUntil: _parseDate(m['generatedUntil']),
      notifyOffsets: switch (m['notifyOffsets']) {
        final List<Object?> list => [
          for (final o in list)
            if (o is num) o.toInt(),
        ],
        _ => null,
      },
    );
  }
}

/// ルーティンの予定の ID（ルーティンと日付で1つに決まる）。
String routineBlockId(String routineId, DateTime day) =>
    'routine_${routineId}_${_date(day).replaceAll('-', '')}';

/// 設定に保存してあるルーティンの一覧（開始時刻順）。
List<Routine> routinesFromConfig(Map<String, Object?> config) => [
  for (final r in (config['routines'] as List?) ?? const [])
    ?Routine.fromMap(r),
]..sort(compareRoutines);

int compareRoutines(Routine a, Routine b) {
  final w = (a.weekdays.reduce((x, y) => x < y ? x : y))
      .compareTo(b.weekdays.reduce((x, y) => x < y ? x : y));
  if (w != 0) return w;
  final s = a.startMin.compareTo(b.startMin);
  return s != 0 ? s : a.title.compareTo(b.title);
}

Map<String, Object?> routinesToConfig(List<Routine> routines) => {
  'routines': [for (final r in routines) r.toMap()],
};

/// 「月・水・金」のような曜日の表示。毎日・平日はまとめる。
String weekdaysLabel(Set<int> weekdays) {
  final sorted = weekdays.toList()..sort();
  if (sorted.length == 7) return '毎日';
  if (sorted.length == 5 && sorted.every((w) => w <= 5)) return '平日';
  if (sorted.length == 2 && sorted.contains(6) && sorted.contains(7)) {
    return '土日';
  }
  return sorted.map((w) => weekdayLabels[w - 1]).join('・');
}

/// 「9:00–10:30」のような時刻の表示。
String minutesRange(int startMin, int endMin) {
  String f(int m) => '${m ~/ 60}:${(m % 60).toString().padLeft(2, '0')}';
  return '${f(startMin)}–${f(endMin)}';
}

/// ルーティンの予定を作る最後の日（今日から [routineHorizonDays] 日先。終わりの日があればそこまで）。
DateTime horizonFor(Routine r, DateTime today) {
  final h = addDays(dateOnly(today), routineHorizonDays);
  return r.endDate != null && r.endDate!.isBefore(h) ? r.endDate! : h;
}

/// [from]〜[to]（どちらも含む）のうち、ルーティンの予定がある日。
Iterable<DateTime> _occurrences(Routine r, DateTime from, DateTime to) sync* {
  for (var d = dateOnly(from); !d.isAfter(to); d = addDays(d, 1)) {
    if (r.occursOn(d)) yield d;
  }
}

/// ルーティンを作った・変えたときに、カレンダーの予定を合わせる。
///
/// - [existing]：このルーティンの groupId を持つ予定
/// - これから（[now] 以降）の予定は、ルーティンの今の内容に合わせる（足す・直す・消す）
/// - 今まさに行われている回は、なければ足す（あれば触らない）
/// - 終わった予定と、完了にした予定はそのまま残す
///
/// 合わせたあとのルーティン（予定を作った日を更新したもの）も返す。
(ChangeSet, Routine) rebuildRoutine(
  Routine r,
  List<Block> existing,
  DateTime now,
) {
  final today = dateOnly(now);
  final until = horizonFor(r, today);
  final wanted = {
    for (final d in _occurrences(r, today, until))
      if (r.blockOn(d).end.isAfter(now)) routineBlockId(r.id, d): r.blockOn(d),
  };
  final current = {for (final b in existing) b.id: b};
  final upserts = <Block>[];
  final deletes = <String>[];
  for (final b in existing) {
    if (b.start.isBefore(now) || b.isDone) continue;
    if (!wanted.containsKey(b.id)) deletes.add(b.id);
  }
  for (final w in wanted.values) {
    final c = current[w.id];
    if (c == null) {
      upserts.add(w);
    } else if (!c.start.isBefore(now) && !c.isDone && c != w) {
      upserts.add(w);
    }
  }
  final latest = until.isBefore(today) ? r.generatedUntil : until;
  return (
    ChangeSet(upsertBlocks: upserts, deleteBlockIds: deletes),
    r.copyWith(generatedUntil: latest),
  );
}

/// アプリを開いたときに、日がたって足りなくなったルーティンの予定を足す。
///
/// まだ予定を作っていない日（`generatedUntil` の次の日から）だけを足すので、
/// 1回だけ消した予定（休講など）が戻ってくることはない。
/// [existing] は今日から [routineHorizonDays] 日先までの予定（同じ予定を二重に作らないため）。
(ChangeSet, List<Routine>) extendRoutines(
  List<Routine> routines,
  List<Block> existing,
  DateTime now,
) {
  final today = dateOnly(now);
  final ids = {for (final b in existing) b.id};
  final upserts = <Block>[];
  final updated = <Routine>[];
  for (final r in routines) {
    final until = horizonFor(r, today);
    var from = today.isAfter(r.startDate) ? today : r.startDate;
    final done = r.generatedUntil;
    if (done != null && !addDays(done, 1).isBefore(from)) {
      from = addDays(done, 1);
    }
    if (from.isAfter(until)) {
      updated.add(r);
      continue;
    }
    for (final d in _occurrences(r, from, until)) {
      final b = r.blockOn(d);
      if (!ids.contains(b.id) && b.end.isAfter(now)) upserts.add(b);
    }
    updated.add(r.copyWith(generatedUntil: until));
  }
  return (ChangeSet(upsertBlocks: upserts), updated);
}

/// ルーティンを消すときに、これからの予定も消す差分（終わった予定・完了した予定は残す）。
ChangeSet removeRoutineBlocks(List<Block> existing, DateTime now) => ChangeSet(
  deleteBlockIds: [
    for (final b in existing)
      if (!b.start.isBefore(now) && !b.isDone) b.id,
  ],
);
