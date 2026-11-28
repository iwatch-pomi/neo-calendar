import 'models.dart';

/// 複数の書き込みを1回でまとめて反映するための差分。
///
/// 一括ずらし・予定パック適用・培養開始などは複数ブロックを同時に変えるため、
/// これを単位として適用し（Firestoreでは batch write）、[inverse] で元に戻す。
class ChangeSet {
  const ChangeSet({
    this.upsertBlocks = const [],
    this.deleteBlockIds = const [],
    this.upsertTodos = const [],
    this.deleteTodoIds = const [],
  });

  final List<Block> upsertBlocks;
  final List<String> deleteBlockIds;
  final List<Todo> upsertTodos;
  final List<String> deleteTodoIds;

  bool get isEmpty =>
      upsertBlocks.isEmpty &&
      deleteBlockIds.isEmpty &&
      upsertTodos.isEmpty &&
      deleteTodoIds.isEmpty;

  ChangeSet merge(ChangeSet other) => ChangeSet(
    upsertBlocks: [...upsertBlocks, ...other.upsertBlocks],
    deleteBlockIds: [...deleteBlockIds, ...other.deleteBlockIds],
    upsertTodos: [...upsertTodos, ...other.upsertTodos],
    deleteTodoIds: [...deleteTodoIds, ...other.deleteTodoIds],
  );

  /// この差分を打ち消す差分を作る。
  ///
  /// [blocksBefore] / [todosBefore] には、変更対象IDの「変更前の状態」を渡す
  /// （存在しなかったIDは含めない＝新規作成扱いで、取り消し時に削除される）。
  ChangeSet inverse({
    required Map<String, Block> blocksBefore,
    required Map<String, Todo> todosBefore,
  }) {
    final upB = <Block>[];
    final delB = <String>[];
    for (final id in {
      ...upsertBlocks.map((b) => b.id),
      ...deleteBlockIds,
    }) {
      final before = blocksBefore[id];
      if (before != null) {
        upB.add(before);
      } else {
        delB.add(id);
      }
    }
    final upT = <Todo>[];
    final delT = <String>[];
    for (final id in {...upsertTodos.map((t) => t.id), ...deleteTodoIds}) {
      final before = todosBefore[id];
      if (before != null) {
        upT.add(before);
      } else {
        delT.add(id);
      }
    }
    return ChangeSet(
      upsertBlocks: upB,
      deleteBlockIds: delB,
      upsertTodos: upT,
      deleteTodoIds: delT,
    );
  }
}
