import 'dart:convert';

import '../../core/event_tint.dart';
import '../../data/models.dart';

/// 旧ラボカレ（labcale.com の Web サービス）から書き出したファイルを、
/// このアプリのデータに変換する。
///
/// - `.json`（format: "labocale-backup"）… 予定・ToDo・テンプレート・培地の記録
/// - `.ics` … 予定だけ（旧ラボカレのものでも、ほかのカレンダーのものでも読める）
///
/// 旧ラボカレの ID から同じ ID を作るので、同じファイルを2回取り込んでも増えない
/// （上書きになる）。.json と .ics の両方を取り込んでも、同じ予定は1つになる。
class ImportBundle {
  const ImportBundle({
    required this.source,
    this.blocks = const [],
    this.todos = const [],
    this.packs = const [],
    this.cultures = const [],
    this.skipped = 0,
    this.recurring = 0,
  });

  /// どこから読んだか（画面に出す）。
  final ImportSource source;
  final List<Block> blocks;
  final List<Todo> todos;
  final List<PlanPack> packs;
  final List<CultureLine> cultures;

  /// 読めずに飛ばした予定の数（日時が壊れている・終日の予定など）。
  final int skipped;

  /// くり返しの予定（.ics）の数。最初の1回だけを取り込む。
  final int recurring;

  bool get isEmpty =>
      blocks.isEmpty && todos.isEmpty && packs.isEmpty && cultures.isEmpty;
}

enum ImportSource {
  legacyJson('旧ラボカレの書き出し（すべて）'),
  legacyIcs('旧ラボカレの書き出し（予定）'),
  ics('カレンダーのファイル（.ics）');

  const ImportSource(this.label);
  final String label;
}

class ImportFormatException implements Exception {
  const ImportFormatException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// 取り込めるファイルの大きさの上限。
const maxImportBytes = 10 * 1024 * 1024;

/// 取り込みで付ける ID の頭。旧ラボカレの ID の前に付ける。
const legacyIdPrefix = 'legacy_';

/// ファイルを読んで変換する。読めないときは [ImportFormatException]。
/// [now] は、培養の「次回継代」が過ぎているかを決めるのに使う。
ImportBundle parseImportFile(
  String fileName,
  String text, {
  required DateTime now,
}) {
  final body = text.startsWith('\uFEFF') ? text.substring(1) : text;
  final trimmed = body.trimLeft();
  if (trimmed.startsWith('{')) return parseLegacyBackup(body, now: now);
  if (trimmed.startsWith('BEGIN:VCALENDAR')) return parseIcs(body);
  final lower = fileName.toLowerCase();
  if (lower.endsWith('.json')) return parseLegacyBackup(body, now: now);
  if (lower.endsWith('.ics')) return parseIcs(body);
  throw const ImportFormatException(
    '読めないファイルです。旧ラボカレで書き出した .json か .ics を選んでください',
  );
}

// ---------------------------------------------------------------------------
// .json（labocale-backup）
// ---------------------------------------------------------------------------

/// 旧ラボカレの実験の色 → このアプリの予定の色。
const _legacyColors = {
  'teal': EventTint.green,
  'violet': EventTint.purple,
  'amber': EventTint.orange,
  'sky': EventTint.blue,
  'rose': EventTint.pink,
  'slate': EventTint.gray,
};

const _taskKindLabels = {
  'operation': '実験操作',
  'wait': '待機時間',
  'culture': '培養時間',
};

ImportBundle parseLegacyBackup(String text, {required DateTime now}) {
  final Object? decoded;
  try {
    decoded = jsonDecode(text);
  } on FormatException {
    throw const ImportFormatException('ファイルが壊れていて読めませんでした');
  }
  if (decoded is! Map || decoded['format'] != 'labocale-backup') {
    throw const ImportFormatException(
      '旧ラボカレで書き出した .json ではないようです（「すべて（.json）」で書き出したファイルを選んでください）',
    );
  }
  final version = decoded['version'];
  if (version is! num || version > 1) {
    throw const ImportFormatException('このファイルの形式には、まだ対応していません');
  }
  final data = decoded['data'];
  if (data is! Map) {
    throw const ImportFormatException('ファイルの中身を読めませんでした');
  }

  List<Map<String, Object?>> rows(String key) => [
    for (final r in (data[key] as List?) ?? const [])
      if (r is Map) Map<String, Object?>.from(r),
  ];

  final experiments = {for (final e in rows('experiments')) e['id']: e};
  var skipped = 0;

  // 予定
  final blocks = <Block>[];
  for (final t in rows('tasks')) {
    final id = _str(t['id']);
    final start = _parseIso(t['start_time']);
    final end = _parseIso(t['end_time']);
    if (id == null || start == null || end == null || !end.isAfter(start)) {
      skipped++;
      continue;
    }
    final exp = experiments[t['experiment_id']];
    final kind = _str(t['task_kind']) ?? 'operation';
    final status = _str(t['status']) ?? 'planned';
    final title = _str(t['title'])?.trim();
    blocks.add(
      Block(
        id: '$legacyIdPrefix$id',
        title:
            (title == null || title.isEmpty ? '無題の予定' : title) +
            (status == 'failed' ? '（失敗）' : ''),
        start: start,
        end: end,
        // 待機・培養は時間が決まっているので「ずらせない」、実験操作は「ずらせる」
        kind: kind == 'operation' ? BlockKind.flex : BlockKind.fixed,
        status: status == 'planned' ? BlockStatus.planned : BlockStatus.done,
        // 同じ実験の予定はまとめて動かせる・消せるように
        groupId: exp == null ? null : '${legacyIdPrefix}exp_${exp['id']}',
        colorValue: exp == null
            ? null
            : BlockTint(
                _legacyColors[exp['color']] ?? EventTint.standard,
                TintStrength.normal,
              ).value,
        note: [
          if (exp != null && _str(exp['name']) != null) '実験：${exp['name']}',
          '種別：${_taskKindLabels[kind] ?? kind}',
          ?_str(t['subtitle']),
          ?_str(t['notes']),
        ].join('\n'),
      ),
    );
  }

  // ToDo
  final todos = <Todo>[
    for (final t in rows('todos'))
      if (_str(t['id']) case final id?)
        Todo(
          id: '$legacyIdPrefix$id',
          title: _str(t['title'])?.trim() ?? '',
          due: _parseIso(t['due_at']),
          done: t['done'] == true,
          createdAt: _parseIso(t['created_at']),
        ),
  ]..removeWhere((t) => t.title.isEmpty);

  // テンプレート → 予定パック
  final stepsByTemplate = <Object?, List<Map<String, Object?>>>{};
  for (final s in rows('templateSteps')) {
    stepsByTemplate.putIfAbsent(s['template_id'], () => []).add(s);
  }
  final packs = <PlanPack>[
    for (final t in rows('templates'))
      if (_str(t['id']) case final id?)
        if (_packItems(stepsByTemplate[id] ?? const []) case final items
            when items.isNotEmpty)
          PlanPack(
            id: '$legacyIdPrefix$id',
            name: _str(t['name'])?.trim() ?? 'テンプレート',
            items: items,
          ),
  ];

  return ImportBundle(
    source: ImportSource.legacyJson,
    blocks: blocks,
    todos: todos,
    packs: packs,
    cultures: _cultureLines(rows('cultureMedia'), now),
    skipped: skipped,
  );
}

bool _looksLikeWait(String title) =>
    RegExp('待機|培養待|インキュベート|静置|反応待').hasMatch(title);

/// テンプレートのステップを、開始からの時間に並べる（旧ラボカレの展開と同じ数え方。
/// 稼働時間や装置の空きによる調整はしない）。
List<TemplateItem> _packItems(List<Map<String, Object?>> steps) {
  final sorted = [...steps]
    ..sort((a, b) => _int(a['step_order']).compareTo(_int(b['step_order'])));
  final items = <TemplateItem>[];
  var cursor = 0;
  var prevWait = 0;
  for (final s in sorted) {
    final title = _str(s['title'])?.trim() ?? '';
    final duration = _int(s['duration_minutes']);
    if (title.isEmpty || duration <= 0) continue;
    final start = cursor + _int(s['offset_from_prev_minutes']) + prevWait;
    items.add(
      TemplateItem(
        title: title,
        offsetMin: start,
        durationMin: duration,
        kind: _looksLikeWait(title) ? BlockKind.fixed : BlockKind.flex,
      ),
    );
    cursor = start + duration;
    prevWait = _int(s['wait_after_minutes']);
  }
  return items;
}

/// 培地の記録（継代元でつながったもの）を、継代の系統にする。元の培地ごとに1つの系統。
List<CultureLine> _cultureLines(
  List<Map<String, Object?>> media,
  DateTime now,
) {
  final byId = {for (final m in media) ?_str(m['id']): m};
  final children = <String, List<String>>{};
  for (final m in byId.values) {
    final parent = _str(m['parent_id']);
    if (parent != null && byId.containsKey(parent)) {
      children.putIfAbsent(parent, () => []).add(m['id']! as String);
    }
  }
  final today = DateTime(now.year, now.month, now.day);

  CultureNode node(Map<String, Object?> m) {
    final id = m['id']! as String;
    final started = _parseDate(m['created_date']) ?? today;
    final expiry = _parseDate(m['expiry_date']);
    final disposed = _parseDate(m['disposed_date']);
    final kids = children[id] ?? const [];
    final interval = expiry == null
        ? 7
        : expiry.difference(started).inDays.clamp(1, 365);
    final firstChild = [
      for (final k in kids) ?_parseDate(byId[k]!['created_date']),
    ]..sort();
    final nextPassage = started.add(Duration(days: interval));
    final status = disposed != null
        ? CultureNodeStatus.discarded
        : kids.isNotEmpty
        ? CultureNodeStatus.passaged
        // 次の継代の日が過ぎているものは、カレンダーに古い予定を作らないよう「保存」にする
        : nextPassage.isBefore(today)
        ? CultureNodeStatus.stored
        : CultureNodeStatus.active;
    final parent = _str(m['parent_id']);
    return CultureNode(
      id: '$legacyIdPrefix$id',
      parentId: parent != null && byId.containsKey(parent)
          ? '$legacyIdPrefix$parent'
          : null,
      name: _str(m['name'])?.trim() ?? '培地',
      // 継代の予定は朝9時に入れる
      startedAt: started.add(const Duration(hours: 9)),
      intervalDays: interval,
      status: status,
      passagedAt: status == CultureNodeStatus.passaged
          ? firstChild.firstOrNull?.add(const Duration(hours: 9))
          : null,
      memo: [
        if (expiry != null) '期限：${_ymd(expiry)}',
        if (disposed != null) '廃棄：${_ymd(disposed)}',
        ?_str(m['note']),
      ].join('\n'),
    );
  }

  final lines = <CultureLine>[];
  for (final m in byId.values) {
    final parent = _str(m['parent_id']);
    if (parent != null && byId.containsKey(parent)) continue; // 元の培地だけ
    final nodes = <CultureNode>[];
    void walk(String id, Set<String> seen) {
      if (!seen.add(id)) return; // 継代元がぐるぐる回っていても止まる
      nodes.add(node(byId[id]!));
      for (final k in children[id] ?? const <String>[]) {
        walk(k, seen);
      }
    }

    walk(m['id']! as String, {});
    lines.add(
      CultureLine(
        id: '$legacyIdPrefix${m['id']}',
        name: _str(m['name'])?.trim() ?? '培養',
        createdAt: _parseIso(m['created_at']) ?? nodes.first.startedAt,
        nodes: nodes,
        finished: nodes.every((n) => n.status == CultureNodeStatus.discarded),
      ),
    );
  }
  return lines;
}

String? _str(Object? v) => v is String && v.isNotEmpty ? v : null;
int _int(Object? v) => v is num ? v.toInt() : 0;

DateTime? _parseIso(Object? v) =>
    v is String ? DateTime.tryParse(v)?.toLocal() : null;

/// "YYYY-MM-DD" を、その日の0時（端末の時刻）にする。
DateTime? _parseDate(Object? v) {
  if (v is! String) return null;
  final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch(v);
  if (m == null) return null;
  return DateTime(int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!));
}

String _ymd(DateTime d) => '${d.year}/${d.month}/${d.day}';

// ---------------------------------------------------------------------------
// .ics
// ---------------------------------------------------------------------------

ImportBundle parseIcs(String text) {
  final lines = _unfold(text);
  if (!lines.any((l) => l.toUpperCase() == 'BEGIN:VCALENDAR')) {
    throw const ImportFormatException('カレンダーのファイル（.ics）として読めませんでした');
  }
  final legacy = lines.any(
    (l) => l.toUpperCase().startsWith('PRODID:') && l.contains('labcale.com'),
  );
  final blocks = <Block>[];
  var skipped = 0;
  var recurring = 0;
  Map<String, _IcsProp>? event;
  // 予定の中にある別のかたまり（通知の VALARM など）の深さ。その中の説明や長さは予定のものではない
  var nested = 0;
  for (final line in lines) {
    final upper = line.toUpperCase();
    if (upper == 'BEGIN:VEVENT') {
      event = {};
      nested = 0;
    } else if (event != null && upper.startsWith('BEGIN:')) {
      nested++;
    } else if (nested > 0) {
      if (upper.startsWith('END:')) nested--;
    } else if (upper == 'END:VEVENT') {
      final b = event == null ? null : _icsBlock(event, legacy: legacy);
      if (b == null) {
        skipped++;
      } else {
        blocks.add(b);
        if (event!.containsKey('RRULE')) recurring++;
      }
      event = null;
    } else if (event != null) {
      final p = _IcsProp.parse(line);
      // 同じ名前が2つあれば最初のものを使う
      if (p != null) event.putIfAbsent(p.name, () => p);
    }
  }
  return ImportBundle(
    source: legacy ? ImportSource.legacyIcs : ImportSource.ics,
    blocks: blocks,
    skipped: skipped,
    recurring: recurring,
  );
}

/// 折り返された行（先頭が空白・タブ）をつなぐ。
List<String> _unfold(String text) {
  final out = <String>[];
  for (final raw in text.split(RegExp(r'\r\n|\n|\r'))) {
    if ((raw.startsWith(' ') || raw.startsWith('\t')) && out.isNotEmpty) {
      out[out.length - 1] += raw.substring(1);
    } else if (raw.isNotEmpty) {
      out.add(raw);
    }
  }
  return out;
}

class _IcsProp {
  const _IcsProp(this.name, this.params, this.value);
  final String name;
  final Map<String, String> params;
  final String value;

  static _IcsProp? parse(String line) {
    // 値の中の「:」は区切りではない。名前と引数の部分には「"」で囲んだ「:」があり得る
    var quoted = false;
    var colon = -1;
    for (var i = 0; i < line.length; i++) {
      final c = line[i];
      if (c == '"') quoted = !quoted;
      if (c == ':' && !quoted) {
        colon = i;
        break;
      }
    }
    if (colon <= 0) return null;
    final head = line.substring(0, colon).split(';');
    return _IcsProp(head.first.toUpperCase(), {
      for (final p in head.skip(1))
        if (p.indexOf('=') case final eq when eq > 0)
          p.substring(0, eq).toUpperCase(): p.substring(eq + 1),
    }, line.substring(colon + 1));
  }
}

String _unescape(String v) => v.replaceAllMapped(
  RegExp(r'\\([\\;,nN])'),
  (m) => switch (m[1]!) {
    'n' || 'N' => '\n',
    final c => c,
  },
);

/// 20261221T010000Z（UTC）・20261221T100000（その土地の時刻）を読む。終日（日付だけ）は null。
DateTime? _icsDateTime(_IcsProp? p) {
  if (p == null || p.params['VALUE']?.toUpperCase() == 'DATE') return null;
  final m = RegExp(r'^(\d{4})(\d{2})(\d{2})T(\d{2})(\d{2})(\d{2})?(Z?)$')
      .firstMatch(p.value.trim());
  if (m == null) return null;
  final parts = [for (var i = 1; i <= 6; i++) int.tryParse(m[i] ?? '0') ?? 0];
  return m[7] == 'Z'
      ? DateTime.utc(
          parts[0],
          parts[1],
          parts[2],
          parts[3],
          parts[4],
          parts[5],
        ).toLocal()
      : DateTime(parts[0], parts[1], parts[2], parts[3], parts[4], parts[5]);
}

Block? _icsBlock(Map<String, _IcsProp> e, {required bool legacy}) {
  final start = _icsDateTime(e['DTSTART']);
  if (start == null) return null;
  var end = _icsDateTime(e['DTEND']);
  if (end == null) {
    final dur = RegExp(r'^PT(?:(\d+)H)?(?:(\d+)M)?$')
        .firstMatch(e['DURATION']?.value.trim() ?? '');
    end = dur == null
        ? start.add(const Duration(hours: 1))
        : start.add(
            Duration(
              hours: int.tryParse(dur[1] ?? '') ?? 0,
              minutes: int.tryParse(dur[2] ?? '') ?? 0,
            ),
          );
  }
  if (!end.isAfter(start)) return null;

  final uid = e['UID']?.value.trim();
  final title = _unescape(e['SUMMARY']?.value ?? '').trim();
  final description = _unescape(e['DESCRIPTION']?.value ?? '').trim();
  final cancelled = e['STATUS']?.value.trim().toUpperCase() == 'CANCELLED';

  // 旧ラボカレの .ics：.json と同じ ID にし、説明から種類と状態を読む
  final legacyId = legacy && uid != null && uid.endsWith('@labcale.com')
      ? uid.substring(0, uid.length - '@labcale.com'.length)
      : null;
  final done = legacy && description.contains('状態: 完了');
  final operation = legacy && description.contains('種別: 実験操作');

  return Block(
    id: legacyId != null && RegExp(r'^[\w-]+$').hasMatch(legacyId)
        ? '$legacyIdPrefix$legacyId'
        : 'ics_${_hash(uid ?? '$title\n${start.toIso8601String()}')}',
    title: (title.isEmpty ? '無題の予定' : title) + (cancelled ? '（失敗）' : ''),
    start: start,
    end: end,
    kind: operation ? BlockKind.flex : BlockKind.fixed,
    status: done || cancelled ? BlockStatus.done : BlockStatus.planned,
    note: description,
  );
}

/// ID 用の短い文字列（FNV-1a 64bit）。
String _hash(String s) {
  var h = BigInt.parse('cbf29ce484222325', radix: 16);
  final prime = BigInt.parse('100000001b3', radix: 16);
  final mask = (BigInt.one << 64) - BigInt.one;
  for (final b in utf8.encode(s)) {
    h = ((h ^ BigInt.from(b)) * prime) & mask;
  }
  return h.toRadixString(16).padLeft(16, '0');
}
