import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'ai/ai_models.dart';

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

/// アドオン一覧に出す、使っているところの画像。
class AddonPreview {
  const AddonPreview(this.asset, this.caption);

  /// assets/addon_previews/ の画像。
  final String asset;

  /// 画像の下に出す説明。
  final String caption;
}

/// カレンダーを自分向けにカスタムする「アドオン」。
///
/// 現在はアプリに組み込まれたアドオンのみ（[addonRegistry] に登録）。
/// 有効／無効はユーザーごとに保存される。
abstract class CalendarAddon {
  const CalendarAddon();

  String get id;
  String get name;

  /// アドオン一覧に表示する一行の説明。
  String get tagline;

  /// 詳しい説明。
  String get description;
  IconData get icon;
  Color get color;

  /// オンにしたあと、どこで使えるか（アドオン一覧のカードに出す）。
  String? get whereToUse => null;

  /// タブに出すときの短い名前。null なら、タブにはできない
  /// （ほかの画面の中で働くアドオンや、設定だけのアドオン）。
  String? get tabLabel => null;

  /// アドオン一覧に出す、使い方の分かる画像（左から順に）。
  List<AddonPreview> get previews => const [];

  /// まだユーザーが有効／無効を選んでいないときに有効とみなすか。
  bool get defaultEnabled => false;

  /// オンにするのに必要な有料プラン（無料のアドオンは null）。
  /// 加入していないときにオンにしようとすると、有料プランの画面を開く。
  AiPlan? get requiredPlan => null;

  /// [plan] でこのアドオンを使えるか。
  bool availableOn(AiPlan plan) =>
      requiredPlan == null || plan.index >= requiredPlan!.index;

  /// アドオンの専用画面。
  Widget buildHome(BuildContext context);

  /// タイムラインの「＋」メニューに追加する操作。
  List<QuickAction> quickActions() => const [];
}
