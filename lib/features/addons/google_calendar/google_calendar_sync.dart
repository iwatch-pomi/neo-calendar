import 'dart:convert';

import '../../../data/change_set.dart';
import '../../../data/models.dart';
import 'google_calendar_remote.dart';

/// このアドオンが作る予定の addonId。
const googleCalendarAddonId = 'google_calendar';

/// Googleの予定に対応するブロックのID。
///
/// どの端末で同期しても同じIDになるようにし、予定が重複しないようにする。
String googleBlockId(String calendarId, String eventId) {
  final cal = base64Url.encode(utf8.encode(calendarId)).replaceAll('=', '');
  return 'gcal_${cal}_$eventId';
}

/// Googleの予定を、ずらせない予定（fixed）として取り込む差分を作る。
///
/// - [existing]：同期する期間にある、このアドオンが作った予定
/// - [events]：今回取得できたカレンダーごとの予定（キー＝カレンダーID）
/// - [selected]：取り込む設定になっているカレンダーID
///
/// 取得できなかったカレンダーの予定は、通信エラーで消えないよう触らない。
ChangeSet planGoogleSync({
  required List<Block> existing,
  required Map<String, List<GEvent>> events,
  required Set<String> selected,
}) {
  final byId = {for (final b in existing) b.id: b};
  final upserts = <Block>[];
  final seen = <String>{};

  for (final entry in events.entries) {
    if (!selected.contains(entry.key)) continue;
    for (final e in entry.value) {
      final id = googleBlockId(e.calendarId, e.id);
      seen.add(id);
      final local = byId[id];
      if (local == null) {
        upserts.add(
          Block(
            id: id,
            title: e.title,
            start: e.start,
            end: e.end,
            kind: BlockKind.fixed,
            addonId: googleCalendarAddonId,
            externalId: e.id,
            externalCalendarId: e.calendarId,
            note: e.description,
          ),
        );
      } else if (local.title != e.title ||
          local.start != e.start ||
          local.end != e.end ||
          local.note != e.description) {
        // Googleが正。完了などNeoCalendar側だけの状態はそのまま残す
        upserts.add(
          local.copyWith(
            title: e.title,
            start: e.start,
            end: e.end,
            note: e.description,
          ),
        );
      }
    }
  }

  final deletes = <String>[
    for (final b in existing)
      if (b.isExternal &&
          !seen.contains(b.id) &&
          (!selected.contains(b.externalCalendarId) ||
              events.containsKey(b.externalCalendarId)))
        b.id,
  ];
  return ChangeSet(upsertBlocks: upserts, deleteBlockIds: deletes);
}

/// NeoCalendarでの変更のうち、Googleに反映すべきもの。
class GooglePush {
  const GooglePush({this.updates = const [], this.deletes = const []});
  final List<Block> updates;
  final List<Block> deletes;
  bool get isEmpty => updates.isEmpty && deletes.isEmpty;
}

/// 反映した差分 [applied] と、その逆差分 [inverse]（変更前の状態）から、
/// Googleに送る更新・削除を決める。完了など、Googleに無い項目だけの変更は送らない。
GooglePush planGooglePush(ChangeSet applied, ChangeSet inverse) {
  final before = {for (final b in inverse.upsertBlocks) b.id: b};
  final updates = <Block>[
    for (final b in applied.upsertBlocks)
      if (b.isExternal &&
          !(before[b.id] != null &&
              before[b.id]!.title == b.title &&
              before[b.id]!.start == b.start &&
              before[b.id]!.end == b.end &&
              before[b.id]!.note == b.note))
        b,
  ];
  final deletes = <Block>[
    for (final id in applied.deleteBlockIds)
      if (before[id]?.isExternal ?? false) before[id]!,
  ];
  return GooglePush(updates: updates, deletes: deletes);
}
