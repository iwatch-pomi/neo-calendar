import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/event_tint.dart';
import '../../../core/theme.dart';
import '../../../core/time_utils.dart';
import '../../../data/providers.dart';
import '../addon_registry.dart';
import 'google_calendar_remote.dart';
import 'google_calendar_sync.dart';

/// 取り込んだ終日の予定を残しておく、アドオン設定のキー。
const allDayConfigKey = 'allDay';

/// 残しておく終日の予定の最大数（同期する期間のぶん）。
const maxAllDayEvents = 300;

/// Googleカレンダーから取り込んだ終日の予定（見るだけ。ラボカレからは変えない）。
///
/// 時間の決まった予定とちがい、1日の予定（ブロック）にはせず、日付の上に帯で出す。
class AllDayEvent {
  const AllDayEvent({
    required this.id,
    required this.calendarId,
    required this.title,
    required this.start,
    required this.end,
  });

  final String id;
  final String calendarId;
  final String title;

  /// 最初の日の0時。
  final DateTime start;

  /// 最後の日の翌日0時（この日は含まない）。
  final DateTime end;

  /// [day] にかかっている予定か。
  bool isOn(DateTime day) {
    final d = dateOnly(day);
    return !d.isBefore(start) && d.isBefore(end);
  }

  /// 期間の表示（1日なら「12月1日(火)」、複数日なら「12月1日(火)〜12月3日(木)」）。
  String get rangeLabel {
    final last = addDays(end, -1);
    return isSameDay(start, last)
        ? formatDay(start)
        : '${formatDay(start)}〜${formatDay(last)}';
  }

  factory AllDayEvent.fromGEvent(GEvent e) => AllDayEvent(
    id: e.id,
    calendarId: e.calendarId,
    title: e.title,
    start: dateOnly(e.start),
    end: dateOnly(e.end),
  );

  Map<String, Object?> toMap() => {
    'id': id,
    'c': calendarId,
    't': title,
    's': _date(start),
    'e': _date(end),
  };

  static AllDayEvent? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'];
    final s = DateTime.tryParse('${raw['s']}');
    final e = DateTime.tryParse('${raw['e']}');
    if (id is! String || s == null || e == null) return null;
    return AllDayEvent(
      id: id,
      calendarId: raw['c'] as String? ?? '',
      title: raw['t'] as String? ?? '（タイトルなし）',
      start: DateTime(s.year, s.month, s.day),
      end: DateTime(e.year, e.month, e.day),
    );
  }

  static String _date(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';
}

/// 取り込んだ予定のうち終日のものを、設定に残す形にする（日付順・最大 [maxAllDayEvents] 件）。
List<Map<String, Object?>> encodeAllDayEvents(Iterable<GEvent> events) {
  final list = [
    for (final e in events)
      if (e.allDay) AllDayEvent.fromGEvent(e),
  ]..sort((a, b) => a.start.compareTo(b.start));
  return [for (final e in list.take(maxAllDayEvents)) e.toMap()];
}

/// 取り込んである終日の予定（アドオンがオフ・未接続なら空）。
final googleAllDayEventsProvider = Provider<List<AllDayEvent>>((ref) {
  if (!ref.watch(addonIsEnabledProvider(googleCalendarAddonId))) {
    return const [];
  }
  final config =
      (ref.watch(addonConfigProvider).value ?? const {})[googleCalendarAddonId];
  if (config == null || config['account'] == null) return const [];
  final raw = config[allDayConfigKey];
  if (raw is! List) return const [];
  return [for (final m in raw) ?AllDayEvent.fromMap(m)];
});

/// 取り込んだ Google の予定の色（アドオンの設定「取り込む予定の色」）。
final googleImportTintProvider = Provider<EventTint>((ref) {
  final config =
      (ref.watch(addonConfigProvider).value ?? const {})[googleCalendarAddonId];
  return EventTint.byName(config?['color']);
});

/// 終日の予定の塗り（いつもの色なら、メインカラーの薄い色）。
Color allDayFill(NeoColors neo, EventTint tint) {
  final c = tint.color;
  return c == null
      ? neo.primarySoft
      : Color.lerp(neo.timelineBg, c, TintStrength.normal.fill)!;
}

/// 終日の予定の濃い色（月の表示の帯など）。
Color allDayAccent(NeoColors neo, EventTint tint) => tint.color ?? neo.primary;

/// [day] にかかっている終日の予定。
final googleAllDayOnProvider = Provider.family<List<AllDayEvent>, DateTime>(
  (ref, day) => [
    for (final e in ref.watch(googleAllDayEventsProvider))
      if (e.isOn(day)) e,
  ],
);

/// 日付の上に出す、終日の予定の帯。予定がなければ何も出さない。
class AllDayStrip extends ConsumerWidget {
  const AllDayStrip({
    super.key,
    required this.day,
    this.padding = const EdgeInsets.fromLTRB(16, 0, 16, 6),
  });

  final DateTime day;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final events = ref.watch(googleAllDayOnProvider(dateOnly(day)));
    if (events.isEmpty) return const SizedBox.shrink();
    final neo = context.neo;
    return Padding(
      key: const ValueKey('all-day-strip'),
      padding: padding,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 7, right: 8),
            child: Text(
              '終日',
              style: TextStyle(
                fontSize: 12,
                color: neo.subtle,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          Expanded(
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final e in events)
                  _AllDayChip(key: ValueKey('all-day-${e.id}'), event: e),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _AllDayChip extends ConsumerWidget {
  const _AllDayChip({super.key, required this.event});

  final AllDayEvent event;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final neo = context.neo;
    return Material(
      color: allDayFill(neo, ref.watch(googleImportTintProvider)),
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: () => showAllDayDetail(context, event),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: Text(
            event.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13,
              color: neo.ink,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }
}

/// 終日の予定の中身（期間と、変更は Google で行う案内）を出す。
Future<void> showAllDayDetail(BuildContext context, AllDayEvent event) =>
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(event.title),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${event.rangeLabel}（終日）'),
            const SizedBox(height: 12),
            Text(
              'Googleカレンダーの終日の予定です。変更は Googleカレンダーで行ってください。',
              style: TextStyle(fontSize: 13, color: context.neo.subtle),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('閉じる'),
          ),
        ],
      ),
    );
