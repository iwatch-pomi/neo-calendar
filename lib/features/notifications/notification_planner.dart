import 'package:material_ui/material_ui.dart';

import '../../core/time_utils.dart';
import '../../data/models.dart';
import 'notification_settings.dart';

/// 一度に予約しておく通知の上限（iOS は 64 件までしか予約を残さない）。
const maxScheduledNotifications = 60;

/// 何日先の予定まで通知を予約するか（アプリを開くたびに予約し直す）。
const notificationWindowDays = 8;

/// 予約する通知1件。
@immutable
class PlannedNotification {
  const PlannedNotification({
    required this.fireAt,
    required this.title,
    required this.body,
    required this.blockId,
    required this.offsetMinutes,
    required this.day,
  });

  final DateTime fireAt;
  final String title;
  final String body;
  final String blockId;
  final int offsetMinutes;

  /// 予定の日（通知を押したらこの日を開く）。
  final DateTime day;

  /// 通知を押したときに渡す値（予定の日 yyyy-mm-dd）。
  String get payload =>
      '${day.year.toString().padLeft(4, '0')}-'
      '${day.month.toString().padLeft(2, '0')}-'
      '${day.day.toString().padLeft(2, '0')}';

  @override
  bool operator ==(Object other) =>
      other is PlannedNotification &&
      other.fireAt == fireAt &&
      other.title == title &&
      other.body == body &&
      other.blockId == blockId &&
      other.offsetMinutes == offsetMinutes;

  @override
  int get hashCode => Object.hash(fireAt, title, body, blockId, offsetMinutes);

  @override
  String toString() => 'PlannedNotification($fireAt, $title, $body)';
}

/// 通知を押したときの値から、開く日を読む。
DateTime? dayFromPayload(String? payload) {
  final d = payload == null ? null : DateTime.tryParse(payload);
  return d == null ? null : dateOnly(d);
}

/// 予定と設定から、予約する通知を決める（早い順に最大 [limit] 件）。
///
/// - 予定ごとの通知（[Block.notifyOffsets]）があればそれを、なければ種類ごとの設定を使う
/// - 完了した予定・始めた予定は通知しない
/// - 通知の時刻が [now] より前のものは通知しない
List<PlannedNotification> planNotifications({
  required Iterable<Block> blocks,
  required NotificationSettings settings,
  required DateTime now,
  int limit = maxScheduledNotifications,
}) {
  if (!settings.enabled) return const [];
  final planned = <PlannedNotification>[];
  for (final b in blocks) {
    if (b.status != BlockStatus.planned) continue;
    for (final offset in offsetsFor(b, settings)) {
      final fireAt = b.start.subtract(Duration(minutes: offset));
      if (!fireAt.isAfter(now)) continue;
      planned.add(
        PlannedNotification(
          fireAt: fireAt,
          title: b.title.trim().isEmpty ? '予定' : b.title.trim(),
          body: notificationBody(b, offset, fireAt),
          blockId: b.id,
          offsetMinutes: offset,
          day: dateOnly(b.start),
        ),
      );
    }
  }
  planned.sort((a, b) {
    final c = a.fireAt.compareTo(b.fireAt);
    return c != 0 ? c : a.blockId.compareTo(b.blockId);
  });
  return planned.length > limit ? planned.sublist(0, limit) : planned;
}

/// この予定の通知のタイミング（予定ごとの設定があればそれ、なければ種類ごとの設定）。
List<int> offsetsFor(Block b, NotificationSettings settings) {
  final own = b.notifyOffsets;
  if (own != null) return normalizeOffsets(own);
  final notify = settings.of(notifyCategoryOf(b));
  return notify.active ? notify.offsets : const [];
}

/// 通知の本文。「10分後に始まります · 10:40–12:10」「明日 9:00–10:30 · 1日後に始まります」など。
String notificationBody(Block b, int offsetMinutes, DateTime fireAt) {
  final range = formatRange(b.start, b.end);
  final startDay = dateOnly(b.start);
  final fireDay = dateOnly(fireAt);
  final String when;
  if (isSameDay(startDay, fireDay)) {
    when = range;
  } else if (isSameDay(startDay, addDays(fireDay, 1))) {
    when = '明日 $range';
  } else {
    when = '${formatDay(b.start)} $range';
  }
  if (offsetMinutes <= 0) return '今から · $when';
  return '${durationLabel(offsetMinutes)}後に始まります · $when';
}
