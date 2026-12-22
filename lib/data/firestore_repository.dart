import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

import 'change_set.dart';
import 'models.dart';
import 'repository.dart';

/// Cloud Firestore 実装。データは `users/{uid}/...` 以下に保存する。
///
/// Firestore はモバイルで既定でオフライン永続化が有効なので、
/// 電波のない実験室などでも書き込みはローカルに溜まり、復帰時に同期される。
///
/// ただし、オフラインのあいだ「サーバーに届いた」は返ってこないので、書き込みは少しだけ待って
/// 先へ進む（[_settle]）。待ち続けると「元に戻す」が出ない・画面が閉じないなどになる。
class FirestoreRepository implements CalendarRepository {
  FirestoreRepository({
    required this.uid,
    FirebaseFirestore? firestore,
    this.wait = const Duration(seconds: 3),
  }) : _db = firestore ?? FirebaseFirestore.instance;

  final String uid;
  final FirebaseFirestore _db;

  /// サーバーの返事を待つ時間の上限（過ぎたら、端末に保存できたものとして先へ進む）。
  final Duration wait;

  /// 1つのブロックの最大長。範囲クエリの下限を広げるために使う
  /// （何日も続く Google の予定が、途中の日で消えないように。サーバーの MAX_BLOCK_MS と同じ）。
  static const _maxBlockLength = Duration(days: 7);

  /// 1回にまとめて書ける件数（Firestore の上限は 500）。
  static const _batchLimit = 400;

  /// 書き込みがサーバーに届くのを少しだけ待つ。断られたとき（権限がないなど）はエラーにする。
  /// 時間切れのときは端末に溜まっていて、通信が戻ると Firestore が送る。
  Future<void> _settle(Future<void> write) =>
      // List などを返すものもあるので、void の Future にそろえてから時間を区切る
      write.then<void>((_) {}).timeout(wait, onTimeout: () {});

  /// 1件読む。通信できなければ端末に残っている内容を使い、それもなければ null（ないものとして扱う）。
  Future<Map<String, dynamic>?> _read(
    DocumentReference<Map<String, dynamic>> ref,
  ) async {
    try {
      return (await ref.get().timeout(wait)).data();
    } on TimeoutException {
      // 下で端末の内容を読む
    } on FirebaseException catch (e) {
      if (e.code != 'unavailable') rethrow;
    }
    try {
      return (await ref.get(const GetOptions(source: Source.cache))).data();
    } on FirebaseException {
      return null;
    }
  }

  /// 読めないもの（壊れたデータ・新しい版のアプリの形式など）は飛ばす。
  /// 1件のせいで、予定がすべて出なくならないように。
  static List<T> _parse<T>(
    QuerySnapshot<Map<String, dynamic>> snap,
    T Function(String id, Map<String, Object?> data) fromMap,
  ) {
    final out = <T>[];
    for (final d in snap.docs) {
      try {
        out.add(fromMap(d.id, _decode(d.data())));
      } catch (e) {
        debugPrint('読めないデータを飛ばしました（$T）: $e');
      }
    }
    return out;
  }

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
    final list = _parse(snap, Block.fromMap);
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
      _parse(s, Todo.fromMap);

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
    T? tryParse<T>(T Function() parse) {
      try {
        return parse();
      } catch (_) {
        return null; // 壊れたデータは「なかった」ものとして扱う
      }
    }

    await Future.wait([
      for (final id in blockIds)
        _read(_blocks.doc(id)).then((d) {
          if (d == null) return;
          final b = tryParse(() => Block.fromMap(id, _decode(d)));
          if (b != null) blocksBefore[id] = b;
        }),
      for (final id in todoIds)
        _read(_todos.doc(id)).then((d) {
          if (d == null) return;
          final t = tryParse(() => Todo.fromMap(id, _decode(d)));
          if (t != null) todosBefore[id] = t;
        }),
    ]);

    final now = DateTime.now();
    final writes = <void Function(WriteBatch)>[
      for (final id in changes.deleteBlockIds)
        (batch) => batch.delete(_blocks.doc(id)),
      for (final b in changes.upsertBlocks)
        (batch) =>
            batch.set(_blocks.doc(b.id), b.copyWith(updatedAt: now).toMap()),
      for (final id in changes.deleteTodoIds)
        (batch) => batch.delete(_todos.doc(id)),
      for (final t in changes.upsertTodos)
        (batch) => batch.set(_todos.doc(t.id), t.toMap()),
    ];
    // 多いときは分けて書く（1回にまとめられる件数に上限があるため）
    final commits = <Future<void>>[];
    for (var i = 0; i < writes.length; i += _batchLimit) {
      final batch = _db.batch();
      for (final write in writes.skip(i).take(_batchLimit)) {
        write(batch);
      }
      commits.add(batch.commit());
    }
    await _settle(Future.wait(commits));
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
  Future<void> flush() => _db.waitForPendingWrites();

  @override
  Future<void> setAddonEnabled(String addonId, bool enabled) => _settle(
    _addons.doc(addonId).set({'enabled': enabled}, SetOptions(merge: true)),
  );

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
      _settle(
        _addons.doc(addonId).set({'config': config}, SetOptions(merge: true)),
      );

  @override
  Stream<List<PlanPack>> watchPlanPacks() =>
      _packs.snapshots().map((s) => _parse(s, PlanPack.fromMap));

  @override
  Future<void> savePlanPack(PlanPack pack) =>
      _settle(_packs.doc(pack.id).set(pack.toMap()));

  @override
  Future<void> deletePlanPack(String id) => _settle(_packs.doc(id).delete());

  @override
  Stream<List<CultureLine>> watchCultures() =>
      _cultures.snapshots().map((s) => _parse(s, CultureLine.fromMap));

  @override
  Future<void> saveCulture(CultureLine line) =>
      _settle(_cultures.doc(line.id).set(line.toMap()));

  @override
  Future<void> deleteCulture(String id) => _settle(_cultures.doc(id).delete());
}
