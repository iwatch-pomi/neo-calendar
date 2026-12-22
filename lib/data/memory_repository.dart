import 'dart:async';

import 'change_set.dart';
import 'models.dart';
import 'repository.dart';

/// 端末メモリ上のリポジトリ。Firebase未設定時のデモモードとテストで使う。
class MemoryRepository implements CalendarRepository {
  MemoryRepository();

  final Map<String, Block> _blocks = {};
  final Map<String, Todo> _todos = {};
  final Map<String, PlanPack> _packs = {};
  final Map<String, CultureLine> _cultures = {};
  final Map<String, bool> _addons = {};
  final Map<String, Map<String, Object?>> _addonConfigs = {};
  final _changes = StreamController<void>.broadcast();

  void _notify() => _changes.add(null);

  Stream<T> _watch<T>(T Function() read) async* {
    yield read();
    await for (final _ in _changes.stream) {
      yield read();
    }
  }

  List<Block> _range(DateTime from, DateTime to) =>
      sortBlocks(_blocks.values.where((b) => b.overlaps(from, to)));

  List<Block> _group(String groupId) =>
      sortBlocks(_blocks.values.where((b) => b.groupId == groupId));

  @override
  Stream<List<Block>> watchBlocks(DateTime from, DateTime to) =>
      _watch(() => _range(from, to));

  @override
  Future<List<Block>> getBlocks(DateTime from, DateTime to) async =>
      _range(from, to);

  @override
  Stream<List<Block>> watchGroup(String groupId) =>
      _watch(() => _group(groupId));

  @override
  Future<List<Block>> getGroup(String groupId) async => _group(groupId);

  @override
  Stream<List<Todo>> watchTodos() => _watch(() => _todos.values.toList());

  @override
  Future<List<Todo>> getTodos() async => _todos.values.toList();

  @override
  Future<ChangeSet> apply(ChangeSet changes) async {
    final blocksBefore = <String, Block>{
      for (final id in [
        ...changes.upsertBlocks.map((b) => b.id),
        ...changes.deleteBlockIds,
      ])
        if (_blocks[id] != null) id: _blocks[id]!,
    };
    final todosBefore = <String, Todo>{
      for (final id in [
        ...changes.upsertTodos.map((t) => t.id),
        ...changes.deleteTodoIds,
      ])
        if (_todos[id] != null) id: _todos[id]!,
    };
    for (final id in changes.deleteBlockIds) {
      _blocks.remove(id);
    }
    for (final b in changes.upsertBlocks) {
      _blocks[b.id] = b;
    }
    for (final id in changes.deleteTodoIds) {
      _todos.remove(id);
    }
    for (final t in changes.upsertTodos) {
      _todos[t.id] = t;
    }
    _notify();
    return changes.inverse(
      blocksBefore: blocksBefore,
      todosBefore: todosBefore,
    );
  }

  @override
  Future<void> flush() async {}

  @override
  Stream<Map<String, bool>> watchAddonEnabled() =>
      _watch(() => Map<String, bool>.of(_addons));

  @override
  Future<void> setAddonEnabled(String addonId, bool enabled) async {
    _addons[addonId] = enabled;
    _notify();
  }

  @override
  Future<void> deleteAllUserData() async {
    _blocks.clear();
    _todos.clear();
    _packs.clear();
    _cultures.clear();
    _addons.clear();
    _addonConfigs.clear();
    _notify();
  }

  @override
  Stream<Map<String, Map<String, Object?>>> watchAddonConfigs() => _watch(
    () => {
      for (final e in _addonConfigs.entries)
        e.key: Map<String, Object?>.of(e.value),
    },
  );

  @override
  Future<void> setAddonConfig(
    String addonId,
    Map<String, Object?> config,
  ) async {
    (_addonConfigs[addonId] ??= {}).addAll(config);
    _notify();
  }

  @override
  Stream<List<PlanPack>> watchPlanPacks() =>
      _watch(() => _packs.values.toList());

  @override
  Future<void> savePlanPack(PlanPack pack) async {
    _packs[pack.id] = pack;
    _notify();
  }

  @override
  Future<void> deletePlanPack(String id) async {
    _packs.remove(id);
    _notify();
  }

  @override
  Stream<List<CultureLine>> watchCultures() =>
      _watch(() => _cultures.values.toList());

  @override
  Future<void> saveCulture(CultureLine line) async {
    _cultures[line.id] = line;
    _notify();
  }

  @override
  Future<void> deleteCulture(String id) async {
    _cultures.remove(id);
    _notify();
  }
}
