import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/time_utils.dart';
import '../../data/change_set.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/repository.dart';
import '../addons/google_calendar/google_calendar_controller.dart';
import '../scheduler/shift_engine.dart';
import '../scheduler/template_expander.dart';

/// 一括ずらしで収まらなかった予定の扱い。
enum OverflowChoice {
  /// 翌日の朝以降の空き時間へ回す。
  tomorrow,

  /// 予定から外して受信箱（ToDo）へ戻す。
  inbox,

  /// その予定は動かさない（重なったまま残す）。
  keep,
}

/// 画面から呼ぶ操作をまとめたもの。すべての書き込みは [ChangeSet] 単位で行い、
/// 戻り値の逆差分を使えば「元に戻す」ができる。
class CalendarActions {
  CalendarActions(this.ref);

  final Ref ref;

  CalendarRepository get _repo => ref.read(repositoryProvider);
  DateTime _now() => ref.read(clockProvider)();
  String _id() => ref.read(idGeneratorProvider)();

  /// 差分を反映する。Googleカレンダーの予定の変更・削除は、アドオン
  /// 「Googleカレンダー連携」が「編集する」の設定ならGoogleにも反映し、
  /// 「見るだけ」なら元に戻す。
  Future<ChangeSet> apply(ChangeSet changes) async {
    final inverse = await _repo.apply(changes);
    final google = ref.read(googleCalendarControllerProvider);
    if (!await google.revertIfViewOnly(changes, inverse)) {
      google.onApplied(changes, inverse);
    }
    return inverse;
  }

  Future<List<Block>> _dayBlocks(DateTime day) {
    final d = dateOnly(day);
    return _repo.getBlocks(d, addDays(d, 1));
  }

  /// [from] 以降のずらせる予定をまとめて [delta] 後ろへずらす計算だけを行う。
  Future<ShiftResult> previewShift(DateTime from, Duration delta) async {
    final blocks = await _dayBlocks(from);
    return ShiftEngine.shift(
      blocks,
      from: from,
      delta: delta,
      dayEnd: dayEndOf(from),
    );
  }

  /// 一括ずらしの結果を、溢れた予定の扱いと合わせて1つの差分にする。
  Future<ChangeSet> buildShiftChanges(
    ShiftResult result,
    OverflowChoice choice,
    DateTime day,
  ) async {
    final upserts = [...result.moved];
    final deleteBlocks = <String>[];
    final todoUpserts = <Todo>[];
    if (result.overflow.isNotEmpty && choice != OverflowChoice.keep) {
      if (choice == OverflowChoice.tomorrow) {
        final tomorrow = addDays(dateOnly(day), 1);
        final occupied = [...await _dayBlocks(tomorrow)];
        for (final b in result.overflow) {
          final start =
              ShiftEngine.findNextSlot(
                occupied,
                from: morningOf(tomorrow),
                duration: b.duration,
                dayEnd: dayEndOf(tomorrow),
              ) ??
              morningOf(tomorrow);
          final placed = b.movedTo(start);
          occupied.add(placed);
          upserts.add(placed);
        }
      } else {
        final todos = {for (final t in await _repo.getTodos()) t.id: t};
        for (final b in result.overflow) {
          deleteBlocks.add(b.id);
          todoUpserts.add(_todoFromBlock(b, todos[b.todoId]));
        }
      }
    }
    return ChangeSet(
      upsertBlocks: upserts,
      deleteBlockIds: deleteBlocks,
      upsertTodos: todoUpserts,
    );
  }

  Todo _todoFromBlock(Block b, Todo? existing) =>
      existing?.copyWith(clearScheduled: true) ??
      Todo(
        id: _id(),
        title: b.title,
        estimateMin: b.duration.inMinutes,
        createdAt: _now(),
      );

  /// ToDoを [day] の [from] 以降で最初に空いている時間に入れる。
  /// その日に入らなければ null を返す（何も書き込まない）。
  Future<Block?> findSlotForTodo(
    Todo todo,
    DateTime day, {
    DateTime? from,
  }) async {
    final blocks = await _dayBlocks(day);
    final now = _now();
    final start = from ?? (isSameDay(day, now) ? ceilTo(now) : morningOf(day));
    final slot = ShiftEngine.findNextSlot(
      blocks,
      from: start,
      duration: todo.estimate,
      dayEnd: dayEndOf(day),
    );
    if (slot == null) return null;
    return Block(
      id: _id(),
      title: todo.title,
      start: slot,
      end: slot.add(todo.estimate),
      kind: BlockKind.flex,
      todoId: todo.id,
    );
  }

  /// 受信箱のToDoを、[day] の空き時間（作業時間内）へ順番に詰めて入れる。
  /// 入りきらなかったToDoは受信箱に残る。
  Future<ChangeSet> fillFreeTime(DateTime day, List<Todo> todos) async {
    final occupied = [...await _dayBlocks(day)];
    final now = _now();
    final morning = morningOf(day);
    var from = isSameDay(day, now) ? ceilTo(now) : morning;
    if (from.isBefore(morning)) from = morning;
    final blocks = <Block>[];
    final todoUpdates = <Todo>[];
    for (final todo in todos) {
      final slot = ShiftEngine.findNextSlot(
        occupied,
        from: from,
        duration: todo.estimate,
        dayEnd: workEndOf(day),
      );
      if (slot == null) continue;
      final b = Block(
        id: _id(),
        title: todo.title,
        start: slot,
        end: slot.add(todo.estimate),
        todoId: todo.id,
      );
      occupied.add(b);
      blocks.add(b);
      todoUpdates.add(todo.copyWith(scheduledBlockId: b.id));
    }
    return ChangeSet(upsertBlocks: blocks, upsertTodos: todoUpdates);
  }

  /// [day] の作業時間内の空き時間の合計。
  static Duration freeTime(List<Block> blocks, DateTime day, DateTime now) {
    final morning = morningOf(day);
    final end = workEndOf(day);
    var from = isSameDay(day, now) && now.isAfter(morning) ? now : morning;
    if (!from.isBefore(end)) return Duration.zero;
    final busy =
        blocks
            .where((b) => !b.isDone && b.overlaps(from, end))
            .map(
              (b) => (
                b.start.isBefore(from) ? from : b.start,
                b.end.isAfter(end) ? end : b.end,
              ),
            )
            .toList()
          ..sort((a, b) => a.$1.compareTo(b.$1));
    var free = Duration.zero;
    var cursor = from;
    for (final (s, e) in busy) {
      if (s.isAfter(cursor)) free += s.difference(cursor);
      if (e.isAfter(cursor)) cursor = e;
    }
    if (end.isAfter(cursor)) free += end.difference(cursor);
    return free;
  }

  ChangeSet scheduleTodoAt(Todo todo, DateTime start, {Block? block}) {
    final b =
        block ??
        Block(
          id: _id(),
          title: todo.title,
          start: start,
          end: start.add(todo.estimate),
          todoId: todo.id,
        );
    return ChangeSet(
      upsertBlocks: [b],
      upsertTodos: [todo.copyWith(scheduledBlockId: b.id)],
    );
  }

  /// 予定を外してToDo（受信箱）に戻す。
  Future<ChangeSet> returnToInbox(Block block) async {
    final todos = {for (final t in await _repo.getTodos()) t.id: t};
    return ChangeSet(
      deleteBlockIds: [block.id],
      upsertTodos: [_todoFromBlock(block, todos[block.todoId])],
    );
  }

  /// 完了／未完了を切り替える。ToDo由来ならToDo側も同期する。
  Future<ChangeSet> setDone(Block block, bool done) async {
    final updated = block.copyWith(
      status: done ? BlockStatus.done : BlockStatus.planned,
    );
    final todoUpdates = <Todo>[];
    if (block.todoId != null) {
      final todo = (await _repo.getTodos())
          .where((t) => t.id == block.todoId)
          .firstOrNull;
      if (todo != null) todoUpdates.add(todo.copyWith(done: done));
    }
    return ChangeSet(upsertBlocks: [updated], upsertTodos: todoUpdates);
  }

  Future<ChangeSet> deleteBlock(Block block) async {
    final todoUpdates = <Todo>[];
    if (block.todoId != null) {
      final todo = (await _repo.getTodos())
          .where((t) => t.id == block.todoId)
          .firstOrNull;
      if (todo != null) todoUpdates.add(todo.copyWith(clearScheduled: true));
    }
    return ChangeSet(deleteBlockIds: [block.id], upsertTodos: todoUpdates);
  }

  Future<ChangeSet> deleteGroup(String groupId) async {
    final blocks = await _repo.getGroup(groupId);
    return ChangeSet(deleteBlockIds: blocks.map((b) => b.id).toList());
  }

  /// グループ（予定パック・培養）の全ブロックを同じだけ動かす。
  Future<ChangeSet> moveGroup(String groupId, Duration delta) async {
    final blocks = await _repo.getGroup(groupId);
    return ChangeSet(
      upsertBlocks: blocks.map((b) => b.movedBy(delta)).toList(),
    );
  }

  /// テンプレートを分割されたブロック群として登録する差分を作る。
  ChangeSet applyTemplate(
    List<TemplateItem> items, {
    required DateTime anchor,
    required String groupId,
    String? addonId,
    String titlePrefix = '',
  }) {
    return ChangeSet(
      upsertBlocks: expandTemplate(
        items,
        anchor: anchor,
        groupId: groupId,
        newId: _id,
        addonId: addonId,
        titlePrefix: titlePrefix,
      ),
    );
  }

  String newId() => _id();
}

final calendarActionsProvider = Provider<CalendarActions>(CalendarActions.new);
