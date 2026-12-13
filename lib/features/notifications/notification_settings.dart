import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/settings.dart';
import '../../data/models.dart';
import '../addons/google_calendar/google_calendar_sync.dart';
import '../addons/routine/routine_logic.dart';

/// 通知の種類（予定の種類ごとに、通知するか・いつ通知するかを決める）。
enum NotifyCategory {
  fixed('ずらせない予定', '会議・授業など', Icons.lock_outline_rounded),
  flex('ずらせる予定（タスク）', 'ToDo から入れた予定など', Icons.swap_vert_rounded),
  google('Googleカレンダーの予定', 'Googleカレンダー連携で取り込んだ予定', Icons.event_note_rounded),
  routine('ルーティンの予定', 'アドオン「ルーティン（時間割）」の予定', Icons.event_repeat_rounded);

  const NotifyCategory(this.label, this.hint, this.icon);
  final String label;
  final String hint;
  final IconData icon;
}

/// 予定の通知の種類。ルーティン・Google を先に見て、残りはずらせる／ずらせないで分ける。
NotifyCategory notifyCategoryOf(Block b) {
  if (b.addonId == routineAddonId) return NotifyCategory.routine;
  if (isImportedFromGoogle(b)) return NotifyCategory.google;
  return b.isFixed ? NotifyCategory.fixed : NotifyCategory.flex;
}

/// 選びやすい通知のタイミング（予定の何分前か。0 は予定の時刻）。
const notifyOffsetPresets = [0, 5, 10, 15, 30, 60, 120, 1440];

/// 1種類につき設定できるタイミングの数。
const maxOffsetsPerCategory = 5;

/// いちばん前の通知（7日前まで）。
const maxOffsetMinutes = 7 * 1440;

/// 「予定の時刻」「10分前」「1時間30分前」「1日前」のような表示。
String offsetLabel(int minutes) {
  if (minutes <= 0) return '予定の時刻';
  return '${durationLabel(minutes)}前';
}

/// 「10分」「1時間30分」「2日」のような長さの表示。
String durationLabel(int minutes) {
  if (minutes % 1440 == 0) return '${minutes ~/ 1440}日';
  if (minutes < 60) return '$minutes分';
  final h = minutes ~/ 60;
  final m = minutes % 60;
  return m == 0 ? '$h時間' : '$h時間$m分';
}

/// 1種類の通知の設定。
@immutable
class CategoryNotify {
  const CategoryNotify({required this.enabled, required this.offsets});

  final bool enabled;

  /// 予定の何分前に通知するか（小さい順、重複なし）。
  final List<int> offsets;

  bool get active => enabled && offsets.isNotEmpty;

  CategoryNotify copyWith({bool? enabled, List<int>? offsets}) =>
      CategoryNotify(
        enabled: enabled ?? this.enabled,
        offsets: offsets == null ? this.offsets : normalizeOffsets(offsets),
      );

  Map<String, Object?> toJson() => {'enabled': enabled, 'offsets': offsets};

  static CategoryNotify? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final offsets = raw['offsets'];
    return CategoryNotify(
      enabled: raw['enabled'] == true,
      offsets: normalizeOffsets([
        if (offsets is List)
          for (final o in offsets)
            if (o is num) o.toInt(),
      ]),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is CategoryNotify &&
      other.enabled == enabled &&
      listEquals(other.offsets, offsets);

  @override
  int get hashCode => Object.hash(enabled, Object.hashAll(offsets));
}

/// 範囲外を除き、重複をなくして小さい順に並べる。
List<int> normalizeOffsets(Iterable<int> offsets) {
  final list = {
    for (final o in offsets)
      if (o >= 0 && o <= maxOffsetMinutes) o,
  }.toList()..sort();
  return List.unmodifiable(list.take(maxOffsetsPerCategory));
}

/// 通知の設定（端末ごと。通知の許可も端末ごとのため）。
@immutable
class NotificationSettings {
  const NotificationSettings({
    this.enabled = false,
    this.categories = defaultCategories,
  });

  /// 通知を使うか（オンにするときに通知の許可をもらう）。
  final bool enabled;
  final Map<NotifyCategory, CategoryNotify> categories;

  static const defaultCategories = {
    NotifyCategory.fixed: CategoryNotify(enabled: true, offsets: [10]),
    NotifyCategory.flex: CategoryNotify(enabled: true, offsets: [0]),
    // Googleカレンダーのアプリからも通知が届くことが多いので、最初はオフ
    NotifyCategory.google: CategoryNotify(enabled: false, offsets: [10]),
    NotifyCategory.routine: CategoryNotify(enabled: true, offsets: [10]),
  };

  CategoryNotify of(NotifyCategory c) => categories[c] ?? defaultCategories[c]!;

  /// 実際に通知する種類があるか。
  bool get active => enabled && NotifyCategory.values.any((c) => of(c).active);

  NotificationSettings copyWith({
    bool? enabled,
    Map<NotifyCategory, CategoryNotify>? categories,
  }) => NotificationSettings(
    enabled: enabled ?? this.enabled,
    categories: categories ?? this.categories,
  );

  NotificationSettings withCategory(NotifyCategory c, CategoryNotify value) =>
      copyWith(categories: {...categories, c: value});

  Map<String, Object?> toJson() => {
    'enabled': enabled,
    for (final c in NotifyCategory.values) c.name: of(c).toJson(),
  };

  static NotificationSettings fromJson(Object? raw) {
    if (raw is! Map) return const NotificationSettings();
    return NotificationSettings(
      enabled: raw['enabled'] == true,
      categories: {
        for (final c in NotifyCategory.values)
          c: CategoryNotify.fromJson(raw[c.name]) ?? defaultCategories[c]!,
      },
    );
  }

  @override
  bool operator ==(Object other) =>
      other is NotificationSettings &&
      other.enabled == enabled &&
      NotifyCategory.values.every((c) => other.of(c) == of(c));

  @override
  int get hashCode =>
      Object.hash(enabled, Object.hashAll(NotifyCategory.values.map(of)));
}

class NotificationSettingsNotifier extends Notifier<NotificationSettings> {
  static const _key = 'notifications';

  @override
  NotificationSettings build() {
    final raw = ref.watch(sharedPreferencesProvider)?.getString(_key);
    if (raw == null) return const NotificationSettings();
    try {
      return NotificationSettings.fromJson(jsonDecode(raw));
    } catch (_) {
      return const NotificationSettings();
    }
  }

  Future<void> save(NotificationSettings value) async {
    state = value;
    await ref
        .read(sharedPreferencesProvider)
        ?.setString(_key, jsonEncode(value.toJson()));
  }

  Future<void> setEnabled(bool enabled) =>
      save(state.copyWith(enabled: enabled));

  Future<void> setCategory(NotifyCategory c, CategoryNotify value) =>
      save(state.withCategory(c, value));
}

final notificationSettingsProvider =
    NotifierProvider<NotificationSettingsNotifier, NotificationSettings>(
      NotificationSettingsNotifier.new,
    );
