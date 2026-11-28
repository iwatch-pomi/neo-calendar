import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/providers.dart';
import 'addon.dart';
import 'culture/culture_addon.dart';
import 'plan_pack/plan_pack_addon.dart';

/// アプリに組み込まれているアドオンの一覧。新しいアドオンはここに追加する。
const List<CalendarAddon> addonRegistry = [PlanPackAddon(), CultureAddon()];

CalendarAddon? addonById(String? id) =>
    addonRegistry.where((a) => a.id == id).firstOrNull;

/// ユーザーが有効にしているアドオン。
final enabledAddonsProvider = Provider<List<CalendarAddon>>((ref) {
  final enabled = ref.watch(addonEnabledProvider).value ?? const {};
  return addonRegistry.where((a) => enabled[a.id] ?? false).toList();
});
