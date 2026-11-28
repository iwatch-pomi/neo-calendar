import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/models.dart';

/// タイムラインの「＋」メニューにアドオンが追加する操作。
class QuickAction {
  const QuickAction({
    required this.label,
    required this.icon,
    required this.run,
  });

  final String label;
  final IconData icon;

  /// [at] はユーザーが選んでいる時刻（タイムラインを長押しした位置など）。
  final Future<void> Function(BuildContext context, WidgetRef ref, DateTime at)
  run;
}

/// カレンダーを自分向けにカスタムする「アドオン」。
///
/// 現在はアプリに組み込まれたアドオンのみ（[addonRegistry] に登録）。
/// 有効／無効はユーザーごとに保存される。
abstract class CalendarAddon {
  const CalendarAddon();

  String get id;
  String get name;

  /// アドオン一覧に表示する説明。
  String get description;
  IconData get icon;
  Color get color;

  /// アドオンの専用画面。
  Widget buildHome(BuildContext context);

  /// タイムラインの「＋」メニューに追加する操作。
  List<QuickAction> quickActions() => const [];

  /// このアドオンが作った予定に付ける小さなバッジ。
  Widget? blockBadge(BuildContext context, Block block) =>
      block.addonId == id ? Icon(icon, size: 14, color: color) : null;
}
