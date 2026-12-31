import 'package:material_ui/material_ui.dart';

import '../../../core/time_utils.dart';
import '../addon.dart';
import 'ai_chat_screen.dart';
import 'ai_models.dart';

/// AIアシスタント（有料アドオン）：話しかけるだけで予定を組み立てる AIチャット秘書、
/// ホームの「AIのおすすめ」と「AIで更新」、カスタム指示、ストイックのひと言。
class AiAssistantAddon extends CalendarAddon {
  const AiAssistantAddon();

  @override
  String get id => aiAddonId;
  @override
  String get name => 'AIアシスタント';

  @override
  String get tabLabel => 'AI';
  @override
  String get whereToUse => '「AI」のタブ（タブにないときは設定の中）で話しかけられます。ホームにもおすすめが出ます';
  @override
  AiPlan? get requiredPlan => AiPlan.plus;
  @override
  String get tagline => '話すだけで予定を組み立てる（有料）';
  @override
  String get description =>
      'AIに「明日 資料作成2時間」「今日の残りを組み直して」と話しかけるだけで、'
      'ずらせない予定はそのままに、ずらせる予定とToDoを15分単位で組み立てます。'
      'ホームには今日のおすすめを出し、「AIで更新」でAIが考え直します。有料プランで使えます。';
  @override
  IconData get icon => Icons.auto_awesome_rounded;
  @override
  Color get color => const Color(0xFF7C5CDB);
  @override
  List<AddonPreview> get previews => const [
    AddonPreview(
      'assets/addon_previews/ai_assistant_1.webp',
      '話しかけるだけで、AIが空き時間に予定を入れます。元に戻すこともできます',
    ),
    AddonPreview(
      'assets/addon_previews/ai_assistant_2.webp',
      'ホームに今日のおすすめ。「AIで更新」でAIが考え直します',
    ),
  ];

  @override
  Widget buildHome(BuildContext context) => const AiChatScreen();

  @override
  List<QuickAction> quickActions() => [
    QuickAction(
      label: 'AIに頼む',
      icon: Icons.auto_awesome_rounded,
      run: (context, ref, at) =>
          openAiChat(context, initialText: '${formatDay(at)} ${hm(at)}から、'),
    ),
  ];
}
