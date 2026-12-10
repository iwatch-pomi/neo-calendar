/// NeoCalendarのドメインモデル。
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

  /// 外部カレンダー（Googleカレンダー）から取り込んだ予定のイベントID。
  final String? externalId;

  /// 取り込み元のカレンダーID。
  final String? externalCalendarId;

  /// Googleカレンダーなど外部から取り込んだ予定か。
  bool get isExternal => externalId != null;
  final int? colorValue;
  final String note;
  final DateTime? updatedAt;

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
    bool clearTodoId = false,
    bool clearGroupId = false,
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
      colorValue: colorValue ?? this.colorValue,
      note: note ?? this.note,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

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
  };

  factory Block.fromMap(String id, Map<String, Object?> m) => Block(
    id: id,
    title: (m['title'] as String?) ?? '',
    start: m['start']! as DateTime,
    end: m['end']! as DateTime,
    kind: BlockKind.values.byName((m['kind'] as String?) ?? 'flex'),
    status: BlockStatus.values.byName((m['status'] as String?) ?? 'planned'),
    todoId: m['todoId'] as String?,
    addonId: m['addonId'] as String?,
    groupId: m['groupId'] as String?,
    externalId: m['externalId'] as String?,
    externalCalendarId: m['externalCalendarId'] as String?,
    colorValue: (m['colorValue'] as num?)?.toInt(),
    note: (m['note'] as String?) ?? '',
    updatedAt: m['updatedAt'] as DateTime?,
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
      other.note == note;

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
    kind: BlockKind.values.byName((m['kind'] as String?) ?? 'flex'),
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

enum CultureStatus { active, finished }

/// 微生物培養の1ロット。
class Culture {
  const Culture({
    required this.id,
    required this.organism,
    required this.protocolId,
    required this.startedAt,
    this.status = CultureStatus.active,
    this.note = '',
  });

  final String id;
  final String organism;
  final String protocolId;
  final DateTime startedAt;
  final CultureStatus status;
  final String note;

  /// この培養が生成したブロックの groupId（= 培養ID）。
  String get groupId => 'culture:$id';

  Culture copyWith({CultureStatus? status, String? note}) => Culture(
    id: id,
    organism: organism,
    protocolId: protocolId,
    startedAt: startedAt,
    status: status ?? this.status,
    note: note ?? this.note,
  );

  Map<String, Object?> toMap() => {
    'organism': organism,
    'protocolId': protocolId,
    'startedAt': startedAt,
    'status': status.name,
    'note': note,
  };

  factory Culture.fromMap(String id, Map<String, Object?> m) => Culture(
    id: id,
    organism: (m['organism'] as String?) ?? '',
    protocolId: (m['protocolId'] as String?) ?? '',
    startedAt: m['startedAt']! as DateTime,
    status: CultureStatus.values.byName((m['status'] as String?) ?? 'active'),
    note: (m['note'] as String?) ?? '',
  );
}
