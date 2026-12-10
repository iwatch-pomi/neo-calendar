import 'package:cloud_firestore/cloud_firestore.dart';

import 'change_set.dart';
import 'models.dart';
import 'repository.dart';

/// Cloud Firestore 実装。データは `users/{uid}/...` 以下に保存する。
///
/// Firestore はモバイルで既定でオフライン永続化が有効なので、
/// 電波のない実験室などでも書き込みはローカルに溜まり、復帰時に同期される。
class FirestoreRepository implements CalendarRepository {
  FirestoreRepository({required this.uid, FirebaseFirestore? firestore})
    : _db = firestore ?? FirebaseFirestore.instance;

  final String uid;
  final FirebaseFirestore _db;

  /// 1つのブロックの最大長。範囲クエリの下限を広げるために使う。
  static const _maxBlockLength = Duration(days: 2);

  DocumentReference<Map<String, dynamic>> get _user =>
      _db.collection('users').doc(uid);
  CollectionReference<Map<String, dynamic>> get _blocks =>
      _user.collection('blocks');
  CollectionReference<Map<String, dynamic>> get _todos =>
      _user.collection('todos');
  CollectionReference<Map<String, dynamic>> get _packs =>
      _user.collection('planPacks');
  CollectionReference<Map<String, dynamic>> get _cultures =>
      _user.collection('cultures');
  CollectionReference<Map<String, dynamic>> get _addons =>
      _user.collection('addonSettings');

  /// Firestore の Timestamp を DateTime に戻す（トップレベルのみ）。
  static Map<String, Object?> _decode(Map<String, dynamic> data) => {
    for (final e in data.entries)
      e.key: e.value is Timestamp ? (e.value as Timestamp).toDate() : e.value,
  };

  Query<Map<String, dynamic>> _rangeQuery(DateTime from, DateTime to) => _blocks
      .where('start', isGreaterThanOrEqualTo: from.subtract(_maxBlockLength))
      .where('start', isLessThan: to);

  List<Block> _toBlocks(
    QuerySnapshot<Map<String, dynamic>> snap, {
    DateTime? from,
    DateTime? to,
  }) {
    final list = snap.docs.map((d) => Block.fromMap(d.id, _decode(d.data())));
    return sortBlocks(
      from == null || to == null
          ? list
          : list.where((b) => b.overlaps(from, to)),
    );
  }

  @override
  Stream<List<Block>> watchBlocks(DateTime from, DateTime to) => _rangeQuery(
    from,
    to,
  ).snapshots().map((s) => _toBlocks(s, from: from, to: to));

  @override
  Future<List<Block>> getBlocks(DateTime from, DateTime to) async =>
      _toBlocks(await _rangeQuery(from, to).get(), from: from, to: to);

  @override
  Stream<List<Block>> watchGroup(String groupId) =>
      _blocks.where('groupId', isEqualTo: groupId).snapshots().map(_toBlocks);

  @override
  Future<List<Block>> getGroup(String groupId) async =>
      _toBlocks(await _blocks.where('groupId', isEqualTo: groupId).get());

  List<Todo> _toTodos(QuerySnapshot<Map<String, dynamic>> s) =>
      s.docs.map((d) => Todo.fromMap(d.id, _decode(d.data()))).toList();

  @override
  Stream<List<Todo>> watchTodos() => _todos.snapshots().map(_toTodos);

  @override
  Future<List<Todo>> getTodos() async => _toTodos(await _todos.get());

  @override
  Future<ChangeSet> apply(ChangeSet changes) async {
    // 取り消し用に変更前の状態を読む（オフライン時はキャッシュから読まれる）。
    final blockIds = {
      ...changes.upsertBlocks.map((b) => b.id),
      ...changes.deleteBlockIds,
    };
    final todoIds = {
      ...changes.upsertTodos.map((t) => t.id),
      ...changes.deleteTodoIds,
    };
    final blocksBefore = <String, Block>{};
    final todosBefore = <String, Todo>{};
    await Future.wait([
      for (final id in blockIds)
        _blocks.doc(id).get().then((d) {
          if (d.exists) {
            blocksBefore[id] = Block.fromMap(id, _decode(d.data()!));
          }
        }),
      for (final id in todoIds)
        _todos.doc(id).get().then((d) {
          if (d.exists) todosBefore[id] = Todo.fromMap(id, _decode(d.data()!));
        }),
    ]);

    final now = DateTime.now();
    final batch = _db.batch();
    for (final id in changes.deleteBlockIds) {
      batch.delete(_blocks.doc(id));
    }
    for (final b in changes.upsertBlocks) {
      batch.set(_blocks.doc(b.id), b.copyWith(updatedAt: now).toMap());
    }
    for (final id in changes.deleteTodoIds) {
      batch.delete(_todos.doc(id));
    }
    for (final t in changes.upsertTodos) {
      batch.set(_todos.doc(t.id), t.toMap());
    }
    await batch.commit();
    return changes.inverse(
      blocksBefore: blocksBefore,
      todosBefore: todosBefore,
    );
  }

  @override
  Stream<Map<String, bool>> watchAddonEnabled() => _addons.snapshots().map(
    (s) => {
      // 設定だけ保存されていて有効／無効が未設定のアドオンは含めない
      for (final d in s.docs)
        if (d.data()['enabled'] is bool) d.id: d.data()['enabled'] as bool,
    },
  );

  @override
  Future<void> setAddonEnabled(String addonId, bool enabled) =>
      _addons.doc(addonId).set({'enabled': enabled}, SetOptions(merge: true));

  @override
  Future<void> deleteAllUserData() async {
    // AIアシスタントの履歴とおすすめも消す（使用量・プランはサーバーが消す）
    final ai = [_user.collection('aiMessages'), _user.collection('aiBriefs')];
    for (final col in [_blocks, _todos, _packs, _cultures, _addons, ...ai]) {
      while (true) {
        final snap = await col.limit(400).get();
        if (snap.docs.isEmpty) break;
        final batch = _db.batch();
        for (final d in snap.docs) {
          batch.delete(d.reference);
        }
        await batch.commit();
      }
    }
    await _user.delete();
  }

  @override
  Stream<Map<String, Map<String, Object?>>> watchAddonConfigs() =>
      _addons.snapshots().map(
        (s) => {
          for (final d in s.docs)
            if (d.data()['config'] is Map)
              d.id: Map<String, Object?>.from(d.data()['config'] as Map),
        },
      );

  @override
  Future<void> setAddonConfig(String addonId, Map<String, Object?> config) =>
      _addons.doc(addonId).set({'config': config}, SetOptions(merge: true));

  @override
  Stream<List<PlanPack>> watchPlanPacks() => _packs.snapshots().map(
    (s) =>
        s.docs.map((d) => PlanPack.fromMap(d.id, _decode(d.data()))).toList(),
  );

  @override
  Future<void> savePlanPack(PlanPack pack) =>
      _packs.doc(pack.id).set(pack.toMap());

  @override
  Future<void> deletePlanPack(String id) => _packs.doc(id).delete();

  @override
  Stream<List<CultureLine>> watchCultures() => _cultures.snapshots().map(
    (s) => s.docs
        .map((d) => CultureLine.fromMap(d.id, _decode(d.data())))
        .toList(),
  );

  @override
  Future<void> saveCulture(CultureLine line) =>
      _cultures.doc(line.id).set(line.toMap());

  @override
  Future<void> deleteCulture(String id) => _cultures.doc(id).delete();
}
