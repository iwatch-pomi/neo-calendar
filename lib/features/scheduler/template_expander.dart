import '../../data/models.dart';

typedef IdGenerator = String Function();

/// テンプレート（予定パック・培養プロトコル）を、分割されたブロック群に展開する。
///
/// 1つの大きな予定ではなく、項目ごとに独立したブロックを作り、
/// すべてに同じ [groupId] を付けて「まとめて削除・移動」できるようにする。
List<Block> expandTemplate(
  List<TemplateItem> items, {
  required DateTime anchor,
  required String groupId,
  required IdGenerator newId,
  String? addonId,
  int? colorValue,
  String titlePrefix = '',
}) {
  final sorted = [...items]..sort((a, b) => a.offsetMin.compareTo(b.offsetMin));
  return [
    for (final item in sorted)
      Block(
        id: newId(),
        title: '$titlePrefix${item.title}',
        start: anchor.add(Duration(minutes: item.offsetMin)),
        end: anchor.add(Duration(minutes: item.offsetMin + item.durationMin)),
        kind: item.kind,
        addonId: addonId,
        groupId: groupId,
        colorValue: colorValue,
      ),
  ];
}
