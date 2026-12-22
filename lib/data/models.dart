/// ラボカレのドメインモデル。
///
/// Firestore等に依存しない純粋なDartクラスとして定義し、
/// `toMap` / `fromMap` で永続化層と受け渡す（日時は [DateTime] のまま扱い、
/// Firestore固有の Timestamp 変換はリポジトリ側で行う）。
library;

/// 予定の種類。
enum BlockKind {
  /// ずらせない予定（会議・授業など）。赤枠で表示し、一括ずらしの対象外。
  fixed,

  /// ずらせる予定（メール返信・レポート・実験の実行など）。
  flex,
}

enum BlockStatus { planned, doing, done }

/// 保存した名前から選ぶ。知らない名前（新しい版のアプリで増えたものなど）なら [fallback]。
T _byName<T extends Enum>(List<T> values, Object? name, T fallback) =>
    values.where((v) => v.name == name).firstOrNull ?? fallback;

/// カレンダー上の1つの時間ブロック。
class Block {
  const Block({
    required this.id,
    required this.title,
    required this.start,
    required this.end,
    this.kind = BlockKind.flex,
    this.status = BlockStatus.planned,
    this.todoId,
    this.addonId,
    this.groupId,
    this.externalId,
    this.externalCalendarId,
    this.colorValue,
    this.note = '',
    this.updatedAt,
    this.notifyOffsets,
  });

  final String id;
  final String title;
  final DateTime start;
  final DateTime end;
  final BlockKind kind;
  final BlockStatus status;

  /// ToDoから配置された場合の元ToDo。
  final String? todoId;

  /// アドオンが生成した場合のアドオンID。
  final String? addonId;

  /// 予定パック・培養などで一括登録されたブロック群の識別子。
  final String? groupId;

  /// 外部カレンダー（Googleカレンダー）の予定のイベントID。
  /// 取り込んだ予定と、ラボカレで作って Google に追加した予定に付く。
  final String? externalId;

  /// 外部カレンダーのカレンダーID。
  final String? externalCalendarId;

  /// Googleカレンダーなど外部の予定とつながっているか。
  bool get isExternal => externalId != null;
  final int? colorValue;
  final String note;
  final DateTime? updatedAt;

  /// この予定だけの通知（予定の何分前か）。null なら予定の種類ごとの設定に従い、
  /// 空なら通知しない。
  final List<int>? notifyOffsets;

  Duration get duration => end.difference(start);
  bool get isFixed => kind == BlockKind.fixed;
  bool get isFlex => kind == BlockKind.flex;
  bool get isDone => status == BlockStatus.done;

  bool overlaps(DateTime s, DateTime e) => start.isBefore(e) && end.isAfter(s);

  Block copyWith({
    String? title,
    DateTime? start,
    DateTime? end,
    BlockKind? kind,
    BlockStatus? status,
    String? todoId,
    String? addonId,
    String? groupId,
    int? colorValue,
    String? note,
    DateTime? updatedAt,
    List<int>? notifyOffsets,
    bool clearTodoId = false,
    bool clearGroupId = false,
    bool clearNotifyOffsets = false,
    bool clearColorValue = false,
  }) {
    return Block(
      id: id,
      title: title ?? this.title,
      start: start ?? this.start,
      end: end ?? this.end,
      kind: kind ?? this.kind,
      status: status ?? this.status,
      todoId: clearTodoId ? null : (todoId ?? this.todoId),
      addonId: addonId ?? this.addonId,
      groupId: clearGroupId ? null : (groupId ?? this.groupId),
      externalId: externalId,
      externalCalendarId: externalCalendarId,
      colorValue: clearColorValue ? null : (colorValue ?? this.colorValue),
      note: note ?? this.note,
      updatedAt: updatedAt ?? this.updatedAt,
      notifyOffsets: clearNotifyOffsets
          ? null
          : (notifyOffsets ?? this.notifyOffsets),
    );
  }

  /// 外部カレンダー（Googleカレンダー）の予定とつなぐ。両方 null ならつながりを外す。
  Block withExternal(String? calendarId, String? eventId) => Block(
    id: id,
    title: title,
    start: start,
    end: end,
    kind: kind,
    status: status,
    todoId: todoId,
    addonId: addonId,
    groupId: groupId,
    externalId: eventId,
    externalCalendarId: calendarId,
    colorValue: colorValue,
    note: note,
    updatedAt: updatedAt,
    notifyOffsets: notifyOffsets,
  );

  /// 開始・終了を同じだけ動かす。
  Block movedBy(Duration delta) =>
      copyWith(start: start.add(delta), end: end.add(delta));

  /// 長さを保ったまま開始時刻を変える。
  Block movedTo(DateTime newStart) =>
      copyWith(start: newStart, end: newStart.add(duration));

  Map<String, Object?> toMap() => {
    'title': title,
    'start': start,
    'end': end,
    'kind': kind.name,
    'status': status.name,
    'todoId': todoId,
    'addonId': addonId,
    'groupId': groupId,
    'externalId': externalId,
    'externalCalendarId': externalCalendarId,
    'colorValue': colorValue,
    'note': note,
    'updatedAt': updatedAt,
    'notifyOffsets': notifyOffsets,
  };

  factory Block.fromMap(String id, Map<String, Object?> m) => Block(
    id: id,
    title: (m['title'] as String?) ?? '',
    start: m['start']! as DateTime,
    end: m['end']! as DateTime,
    kind: _byName(BlockKind.values, m['kind'], BlockKind.flex),
    status: _byName(BlockStatus.values, m['status'], BlockStatus.planned),
    todoId: m['todoId'] as String?,
    addonId: m['addonId'] as String?,
    groupId: m['groupId'] as String?,
    externalId: m['externalId'] as String?,
    externalCalendarId: m['externalCalendarId'] as String?,
    colorValue: (m['colorValue'] as num?)?.toInt(),
    note: (m['note'] as String?) ?? '',
    updatedAt: m['updatedAt'] as DateTime?,
    notifyOffsets: switch (m['notifyOffsets']) {
      final List<Object?> list => [
        for (final o in list)
          if (o is num) o.toInt(),
      ],
      _ => null,
    },
  );

  @override
  bool operator ==(Object other) =>
      other is Block &&
      other.id == id &&
      other.title == title &&
      other.start == start &&
      other.end == end &&
      other.kind == kind &&
      other.status == status &&
      other.todoId == todoId &&
      other.addonId == addonId &&
      other.groupId == groupId &&
      other.externalId == externalId &&
      other.externalCalendarId == externalCalendarId &&
      other.colorValue == colorValue &&
      other.note == note &&
      _sameInts(other.notifyOffsets, notifyOffsets);

  @override
  int get hashCode => Object.hash(
    id,
    title,
    start,
    end,
    kind,
    status,
    todoId,
    addonId,
    groupId,
    externalId,
    externalCalendarId,
    colorValue,
    note,
    notifyOffsets == null ? null : Object.hashAll(notifyOffsets!),
  );

  @override
  String toString() => 'Block($id "$title" $start-$end ${kind.name})';
}

/// ToDo。`scheduledBlockId` が null のものは「受信箱」に溜まっている状態。
class Todo {
  const Todo({
    required this.id,
    required this.title,
    this.estimateMin = 30,
    this.due,
    this.priority = 1,
    this.scheduledBlockId,
    this.done = false,
    this.createdAt,
  });

  final String id;
  final String title;
  final int estimateMin;
  final DateTime? due;

  /// 0=低, 1=中, 2=高
  final int priority;
  final String? scheduledBlockId;
  final bool done;
  final DateTime? createdAt;

  bool get isUnscheduled => !done && scheduledBlockId == null;
  Duration get estimate => Duration(minutes: estimateMin);

  Todo copyWith({
    String? title,
    int? estimateMin,
    DateTime? due,
    int? priority,
    String? scheduledBlockId,
    bool? done,
    bool clearScheduled = false,
    bool clearDue = false,
  }) => Todo(
    id: id,
    title: title ?? this.title,
    estimateMin: estimateMin ?? this.estimateMin,
    due: clearDue ? null : (due ?? this.due),
    priority: priority ?? this.priority,
    scheduledBlockId: clearScheduled
        ? null
        : (scheduledBlockId ?? this.scheduledBlockId),
    done: done ?? this.done,
    createdAt: createdAt,
  );

  Map<String, Object?> toMap() => {
    'title': title,
    'estimateMin': estimateMin,
    'due': due,
    'priority': priority,
    'scheduledBlockId': scheduledBlockId,
    'done': done,
    'createdAt': createdAt,
  };

  factory Todo.fromMap(String id, Map<String, Object?> m) => Todo(
    id: id,
    title: (m['title'] as String?) ?? '',
    estimateMin: (m['estimateMin'] as num?)?.toInt() ?? 30,
    due: m['due'] as DateTime?,
    priority: (m['priority'] as num?)?.toInt() ?? 1,
    scheduledBlockId: m['scheduledBlockId'] as String?,
    done: (m['done'] as bool?) ?? false,
    createdAt: m['createdAt'] as DateTime?,
  );

  @override
  bool operator ==(Object other) =>
      other is Todo &&
      other.id == id &&
      other.title == title &&
      other.estimateMin == estimateMin &&
      other.due == due &&
      other.priority == priority &&
      other.scheduledBlockId == scheduledBlockId &&
      other.done == done;

  @override
  int get hashCode => Object.hash(
    id,
    title,
    estimateMin,
    due,
    priority,
    scheduledBlockId,
    done,
  );
}

/// テンプレートの1項目。アンカー時刻からの相対オフセットで表す。
class TemplateItem {
  const TemplateItem({
    required this.title,
    required this.offsetMin,
    required this.durationMin,
    this.kind = BlockKind.flex,
  });

  final String title;
  final int offsetMin;
  final int durationMin;
  final BlockKind kind;

  TemplateItem copyWith({
    String? title,
    int? offsetMin,
    int? durationMin,
    BlockKind? kind,
  }) => TemplateItem(
    title: title ?? this.title,
    offsetMin: offsetMin ?? this.offsetMin,
    durationMin: durationMin ?? this.durationMin,
    kind: kind ?? this.kind,
  );

  Map<String, Object?> toMap() => {
    'title': title,
    'offsetMin': offsetMin,
    'durationMin': durationMin,
    'kind': kind.name,
  };

  factory TemplateItem.fromMap(Map<String, Object?> m) => TemplateItem(
    title: (m['title'] as String?) ?? '',
    offsetMin: (m['offsetMin'] as num?)?.toInt() ?? 0,
    durationMin: (m['durationMin'] as num?)?.toInt() ?? 30,
    kind: _byName(BlockKind.values, m['kind'], BlockKind.flex),
  );
}

/// 予定パック：複数の予定をまとめたテンプレート。
class PlanPack {
  const PlanPack({required this.id, required this.name, required this.items});

  final String id;
  final String name;
  final List<TemplateItem> items;

  /// パック全体の所要時間（最初の開始〜最後の終了）。
  Duration get span {
    if (items.isEmpty) return Duration.zero;
    final first = items.map((i) => i.offsetMin).reduce((a, b) => a < b ? a : b);
    final last = items
        .map((i) => i.offsetMin + i.durationMin)
        .reduce((a, b) => a > b ? a : b);
    return Duration(minutes: last - first);
  }

  PlanPack copyWith({String? name, List<TemplateItem>? items}) =>
      PlanPack(id: id, name: name ?? this.name, items: items ?? this.items);

  Map<String, Object?> toMap() => {
    'name': name,
    'items': items.map((i) => i.toMap()).toList(),
  };

  factory PlanPack.fromMap(String id, Map<String, Object?> m) => PlanPack(
    id: id,
    name: (m['name'] as String?) ?? '',
    items: ((m['items'] as List?) ?? const [])
        .map((e) => TemplateItem.fromMap(Map<String, Object?>.from(e as Map)))
        .toList(),
  );
}

/// 培養に使う容器。
enum CultureVessel {
  dish('シャーレ'),
  flask('フラスコ'),
  tube('チューブ');

  const CultureVessel(this.label);
  final String label;
}

/// 1つの培養（ツリーの1つの節）の状態。
enum CultureNodeStatus {
  active('培養中'),
  passaged('継代済み'),
  stored('保存'),
  discarded('廃棄');

  const CultureNodeStatus(this.label);
  final String label;
}

DateTime _parseDate(Object? v) => v is DateTime
    ? v
    : (v is String ? DateTime.tryParse(v) : null) ??
          DateTime.fromMillisecondsSinceEpoch(0);

/// 系統の中の1つの培養。継代すると子の培養ができる。
class CultureNode {
  const CultureNode({
    required this.id,
    required this.name,
    required this.startedAt,
    this.parentId,
    this.vessel = CultureVessel.dish,
    this.intervalDays = 2,
    this.status = CultureNodeStatus.active,
    this.passagedAt,
    this.memo = '',
  });

  final String id;

  /// 継代元の培養。元株（ツリーの一番上）なら null。
  final String? parentId;
  final String name;
  final CultureVessel vessel;
  final DateTime startedAt;

  /// 継代の間隔（日）。
  final int intervalDays;
  final CultureNodeStatus status;

  /// 継代した日時（継代済みのとき）。
  final DateTime? passagedAt;
  final String memo;

  bool get isActive => status == CultureNodeStatus.active;

  /// 次に継代する予定の日時（培養中のときだけ）。開始と同じ時刻にする。
  DateTime? get nextPassageAt => isActive
      ? DateTime(
          startedAt.year,
          startedAt.month,
          startedAt.day + intervalDays,
          startedAt.hour,
          startedAt.minute,
        )
      : null;

  CultureNode copyWith({
    String? name,
    CultureVessel? vessel,
    DateTime? startedAt,
    int? intervalDays,
    CultureNodeStatus? status,
    DateTime? passagedAt,
    String? memo,
  }) => CultureNode(
    id: id,
    parentId: parentId,
    name: name ?? this.name,
    vessel: vessel ?? this.vessel,
    startedAt: startedAt ?? this.startedAt,
    intervalDays: intervalDays ?? this.intervalDays,
    status: status ?? this.status,
    passagedAt: passagedAt ?? this.passagedAt,
    memo: memo ?? this.memo,
  );

  // 入れ子のデータなので、日時は文字列で保存する
  Map<String, Object?> toMap() => {
    'id': id,
    'parentId': parentId,
    'name': name,
    'vessel': vessel.name,
    'startedAt': startedAt.toIso8601String(),
    'intervalDays': intervalDays,
    'status': status.name,
    'passagedAt': passagedAt?.toIso8601String(),
    'memo': memo,
  };

  factory CultureNode.fromMap(Map<String, Object?> m) => CultureNode(
    id: m['id']! as String,
    parentId: m['parentId'] as String?,
    name: (m['name'] as String?) ?? '',
    vessel:
        CultureVessel.values.where((v) => v.name == m['vessel']).firstOrNull ??
        CultureVessel.dish,
    startedAt: _parseDate(m['startedAt']),
    intervalDays: (m['intervalDays'] as num?)?.toInt() ?? 2,
    status:
        CultureNodeStatus.values
            .where((v) => v.name == m['status'])
            .firstOrNull ??
        CultureNodeStatus.active,
    passagedAt: m['passagedAt'] == null ? null : _parseDate(m['passagedAt']),
    memo: (m['memo'] as String?) ?? '',
  );
}

/// 継代培養の系統（元株から継代してできた培養のツリー）。
class CultureLine {
  const CultureLine({
    required this.id,
    required this.name,
    required this.createdAt,
    this.nodes = const [],
    this.finished = false,
  });

  final String id;

  /// 系統の名前（菌種・株名など）。
  final String name;
  final DateTime createdAt;
  final List<CultureNode> nodes;

  /// 系統ごと終了したか（終了すると継代予定をカレンダーから外す）。
  final bool finished;

  /// この系統の継代予定の予定に付ける groupId。
  String get groupId => 'culture:$id';

  CultureNode? node(String? id) => nodes.where((n) => n.id == id).firstOrNull;

  List<CultureNode> get roots => [
    for (final n in nodes)
      if (n.parentId == null || node(n.parentId) == null) n,
  ];

  List<CultureNode> children(String id) => [
    for (final n in nodes)
      if (n.parentId == id) n,
  ];

  List<CultureNode> get activeNodes => [
    for (final n in nodes)
      if (n.isActive) n,
  ];

  /// 一番近い次回継代予定。
  DateTime? get nextPassageAt {
    if (finished) return null;
    final times = [for (final n in nodes) ?n.nextPassageAt]..sort();
    return times.firstOrNull;
  }

  CultureLine copyWith({
    String? name,
    List<CultureNode>? nodes,
    bool? finished,
  }) => CultureLine(
    id: id,
    name: name ?? this.name,
    createdAt: createdAt,
    nodes: nodes ?? this.nodes,
    finished: finished ?? this.finished,
  );

  Map<String, Object?> toMap() => {
    'name': name,
    'createdAt': createdAt,
    'finished': finished,
    'nodes': [for (final n in nodes) n.toMap()],
  };

  factory CultureLine.fromMap(String id, Map<String, Object?> m) => CultureLine(
    id: id,
    // 以前の形式（organism）のデータも名前だけは読めるようにする
    name: (m['name'] ?? m['organism'] ?? '培養') as String,
    createdAt: m['createdAt'] is DateTime
        ? m['createdAt']! as DateTime
        : (m['startedAt'] is DateTime
              ? m['startedAt']! as DateTime
              : DateTime.fromMillisecondsSinceEpoch(0)),
    nodes: [
      for (final e in (m['nodes'] as List?) ?? const [])
        CultureNode.fromMap(Map<String, Object?>.from(e as Map)),
    ],
    finished: (m['finished'] as bool?) ?? m['status'] == 'finished',
  );
}

bool _sameInts(List<int>? a, List<int>? b) {
  if (a == null || b == null) return a == b;
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
