import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/providers.dart';
import 'addon.dart';
import 'ai/ai_addon.dart';
import 'culture/culture_addon.dart';
import 'google_calendar/google_calendar_addon.dart';
import 'plan_pack/plan_pack_addon.dart';
import 'routine/routine_addon.dart';
import 'shift/shift_addon.dart';
import 'theme/theme_addon.dart';

/// アプリに組み込まれているアドオンの一覧。新しいアドオンはここに追加する。
const List<CalendarAddon> addonRegistry = [
  ShiftAddon(),
  GoogleCalendarAddon(),
  PlanPackAddon(),
  RoutineAddon(),
  CultureAddon(),
  ThemeAddon(),
  AiAssistantAddon(),
];

CalendarAddon? addonById(String? id) =>
    addonRegistry.where((a) => a.id == id).firstOrNull;

/// ユーザーが有効にしているアドオン。
final enabledAddonsProvider = Provider<List<CalendarAddon>>((ref) {
  final enabled = ref.watch(addonEnabledProvider).value ?? const {};
  return addonRegistry.where((a) => enabled[a.id] ?? a.defaultEnabled).toList();
});

/// アドオンが有効か（未設定ならアドオンの既定値）。
final addonIsEnabledProvider = Provider.family<bool, String>((ref, id) {
  return ref.watch(enabledAddonsProvider).any((a) => a.id == id);
});
