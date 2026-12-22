import 'change_set.dart';
import 'models.dart';

/// 永続化層の抽象。Firestore実装とメモリ実装（デモモード・テスト用）がある。
abstract class CalendarRepository {
  /// [from] 以上 [to] 未満に重なるブロックを購読する。
  Stream<List<Block>> watchBlocks(DateTime from, DateTime to);
  Future<List<Block>> getBlocks(DateTime from, DateTime to);

  Stream<List<Block>> watchGroup(String groupId);
  Future<List<Block>> getGroup(String groupId);

  Stream<List<Todo>> watchTodos();
  Future<List<Todo>> getTodos();

  /// 差分をまとめて反映し、それを打ち消す差分（取り消し用）を返す。
  Future<ChangeSet> apply(ChangeSet changes);

  /// 溜まっている書き込みが、すべてサーバーに届くまで待つ（引き継ぎのあとなど。
  /// ほかの書き込みは、通信できないときは端末に保存した時点で終わる）。
  Future<void> flush();

  Stream<Map<String, bool>> watchAddonEnabled();
  Future<void> setAddonEnabled(String addonId, bool enabled);

  /// このユーザーのデータをすべて削除する（アカウント削除用）。
  Future<void> deleteAllUserData();

  /// アドオンごとの設定（アドオンID → 設定値のMap）。
  Stream<Map<String, Map<String, Object?>>> watchAddonConfigs();

  /// アドオンの設定を更新する（渡したキーだけ上書き）。
  Future<void> setAddonConfig(String addonId, Map<String, Object?> config);

  Stream<List<PlanPack>> watchPlanPacks();
  Future<void> savePlanPack(PlanPack pack);
  Future<void> deletePlanPack(String id);

  Stream<List<CultureLine>> watchCultures();
  Future<void> saveCulture(CultureLine line);
  Future<void> deleteCulture(String id);
}

List<Block> sortBlocks(Iterable<Block> blocks) => blocks.toList()
  ..sort((a, b) {
    final c = a.start.compareTo(b.start);
    return c != 0 ? c : a.end.compareTo(b.end);
  });
