import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/undo.dart';
import '../../data/providers.dart';
import 'addon.dart';
import 'ai/ai_models.dart';
import 'ai/ai_paywall.dart';
import 'ai/ai_providers.dart';

/// アドオンのスイッチを切り替える。オンにできたら（オフにしたら）true。
///
/// 有料のアドオン（Googleカレンダー連携・AIアシスタント）は、必要なプランに
/// 加入していなければオンにせず、有料プランの画面を開く。そこで加入したら、そのままオンにする。
Future<bool> setAddonOn(
  BuildContext context,
  WidgetRef ref,
  CalendarAddon addon,
  bool on,
) async {
  final repo = ref.read(repositoryProvider);
  if (!on) {
    await repo.setAddonEnabled(addon.id, false);
    return true;
  }
  final required = addon.requiredPlan;
  if (required != null) {
    AiPlan plan;
    try {
      plan = (await ref.read(aiStatusNotifierProvider).load()).plan;
    } catch (_) {
      if (context.mounted) {
        showMessage(context, 'プランを確認できませんでした。通信できるところで、もう一度お試しください');
      }
      return false;
    }
    if (!addon.availableOn(plan)) {
      // 覚えているプランが古いこともある（購入の反映待ち・別の端末で加入など）ので、聞き直す
      try {
        plan = (await ref.read(aiStatusNotifierProvider).refreshPlan()).plan;
      } catch (_) {}
    }
    if (!addon.availableOn(plan)) {
      if (!context.mounted) return false;
      showMessage(
        context,
        required == AiPlan.mini
            ? '${addon.name}は有料プランで使えます'
            : '${addon.name}は${required.label}プランで使えます',
      );
      await openPaywall(context, initial: required);
      if (!context.mounted) return false;
      plan = ref.read(aiStatusProvider).value?.plan ?? AiPlan.none;
      if (!addon.availableOn(plan)) return false;
    }
  }
  await repo.setAddonEnabled(addon.id, true);
  return true;
}
