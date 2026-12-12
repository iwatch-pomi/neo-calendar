import 'dart:convert';

import '../../../data/change_set.dart';
import '../../../data/models.dart';
import '../routine/routine_logic.dart';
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

/// このアプリで Googleカレンダーの予定をどう扱うか（アドオンの設定で最初に選ぶ）。
enum GoogleSyncMode {
  /// 見るだけ：Google の予定は取り込むが、変えない。Google には何も書かない。
  view('見るだけ', 'Googleの予定を取り込んで見るだけ。NeoCalendar からは変えません'),

  /// 編集する：取り込んだ予定の変更・削除を Google にも反映する。
  edit('編集する', '時間やタイトルを変えると、Googleカレンダーにも反映します');

  const GoogleSyncMode(this.label, this.description);
  final String label;
  final String description;

  static GoogleSyncMode? byName(Object? name) =>
      values.where((v) => v.name == name).firstOrNull;
}

/// 「編集する」のとき、NeoCalendar で作った予定のどれを Google に追加するか。
enum GoogleAddFilter {
  none('追加しない', 'NeoCalendar で作った予定は Google に入れません'),
  fixed('ずらせない予定だけ', '会議や授業など、時間の決まった予定だけを入れます'),
  all('ずらせる予定も', '作業などのずらせる予定も入れます。ずらすと Google でも動きます');

  const GoogleAddFilter(this.label, this.description);
  final String label;
  final String description;

  static GoogleAddFilter? byName(Object? name) =>
      values.where((v) => v.name == name).firstOrNull;

  /// この設定で Google に追加する予定か（Google から取り込んだ予定は除く）。
  bool accepts(Block b) {
    // 取り込んだ予定と、ルーティンが毎週作る予定は Google に追加しない
    if (b.isExternal ||
        b.addonId == googleCalendarAddonId ||
        b.addonId == routineAddonId) {
      return false;
    }
    return switch (this) {
      none => false,
      fixed => b.isFixed,
      all => true,
    };
  }

  /// [other] より多くの予定を追加する設定か。
  bool widerThan(GoogleAddFilter other) => index > other.index;
}

/// Google から取り込んだ予定か（NeoCalendar で作って Google に追加した予定ではなく）。
bool isImportedFromGoogle(Block b) =>
    b.isExternal && b.addonId == googleCalendarAddonId;

String _key(String calendarId, String eventId) => '$calendarId\n$eventId';

/// Googleの予定を取り込む差分を作る。
///
/// - [existing]：同期する期間にある NeoCalendar の予定（すべて）
/// - [events]：今回取得できたカレンダーごとの予定（キー＝カレンダーID）
/// - [selected]：取り込む設定になっているカレンダーID
///
/// 取り込むカレンダーの新しい予定は、ずらせない予定（fixed）として追加する。
/// NeoCalendar から追加した予定（[GEvent.neoBlockId]）は、元の予定とつなぎ直す。
/// ただし [relink] が false（見るだけ）なら、つなぎ直さずに、重ならないよう取り込まない。
/// 取り込まないカレンダーでも、つながっている予定の変更・削除は反映する。
/// 取得できなかったカレンダーの予定は、通信エラーで消えないよう触らない。
ChangeSet planGoogleSync({
  required List<Block> existing,
  required Map<String, List<GEvent>> events,
  required Set<String> selected,
  bool relink = true,
}) {
  final byId = {for (final b in existing) b.id: b};
  final upserts = <Block>[];
  final deletes = <String>{};
  final seen = <String>{};

  // Google の予定とつながっている予定。同じ予定に2つつながっていたら、
  // 取り込んだほう（重複）を消して、NeoCalendar で作ったほうを残す。
  final linked = <String, Block>{};
  for (final b in existing.where((b) => b.isExternal)) {
    final k = _key(b.externalCalendarId ?? '', b.externalId!);
    final prev = linked[k];
    if (prev == null) {
      linked[k] = b;
      continue;
    }
    final keep = isImportedFromGoogle(prev) ? b : prev;
    linked[k] = keep;
    deletes.add(identical(keep, b) ? prev.id : b.id);
  }

  for (final entry in events.entries) {
    final importing = selected.contains(entry.key);
    for (final e in entry.value) {
      final k = _key(e.calendarId, e.id);
      final mine = e.neoBlockId == null ? null : byId[e.neoBlockId];
      if (!relink && mine != null && !mine.isExternal) continue;
      final link = linked[k];
      final local =
          (mine != null && !isImportedFromGoogle(mine) ? mine : null) ??
          link ??
          byId[googleBlockId(e.calendarId, e.id)];
      if (link != null && local != null && link.id != local.id) {
        deletes.add(link.id);
      }
      if (local == null) {
        if (!importing) continue;
        final id = googleBlockId(e.calendarId, e.id);
        seen.add(id);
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
        continue;
      }
      seen.add(local.id);
      final moved =
          local.externalId != e.id || local.externalCalendarId != e.calendarId;
      if (moved ||
          local.title != e.title ||
          local.start != e.start ||
          local.end != e.end ||
          local.note != e.description) {
        // Googleが正。完了・ずらせるかなど NeoCalendar 側だけの状態はそのまま残す
        upserts.add(
          local
              .copyWith(
                title: e.title,
                start: e.start,
                end: e.end,
                note: e.description,
              )
              .withExternal(e.calendarId, e.id),
        );
      }
    }
  }

  for (final b in existing) {
    if (!b.isExternal || seen.contains(b.id)) continue;
    final cal = b.externalCalendarId;
    final fetched = events.containsKey(cal);
    if (isImportedFromGoogle(b)) {
      // Google から消えた予定と、取り込むのをやめたカレンダーの予定は消す
      if (fetched || !selected.contains(cal)) deletes.add(b.id);
    } else if (fetched) {
      // NeoCalendar から追加した予定を Google で消したら、こちらも消す
      deletes.add(b.id);
    }
  }
  upserts.removeWhere((b) => deletes.contains(b.id));
  return ChangeSet(upsertBlocks: upserts, deleteBlockIds: deletes.toList());
}

/// NeoCalendarでの変更のうち、Googleに反映すべきもの。
class GooglePush {
  const GooglePush({
    this.updates = const [],
    this.deletes = const [],
    this.inserts = const [],
  });
  final List<Block> updates;
  final List<Block> deletes;

  /// Google に新しく追加する予定（NeoCalendar で作ったもの）。
  final List<Block> inserts;
  bool get isEmpty => updates.isEmpty && deletes.isEmpty && inserts.isEmpty;
}

/// 反映した差分 [applied] と、その逆差分 [inverse]（変更前の状態）から、
/// Googleに送る更新・削除・追加を決める。完了など、Googleに無い項目だけの変更は送らない。
///
/// [addFilter] に合う予定は、新しく作ったとき・合うように変えたときに追加する
/// （前からある予定は、設定を変えたときに別に追加する）。
GooglePush planGooglePush(
  ChangeSet applied,
  ChangeSet inverse, {
  GoogleAddFilter addFilter = GoogleAddFilter.none,
}) {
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
  final inserts = <Block>[
    for (final b in applied.upsertBlocks)
      if (addFilter.accepts(b) &&
          (before[b.id] == null || !addFilter.accepts(before[b.id]!)))
        b,
  ];
  return GooglePush(updates: updates, deletes: deletes, inserts: inserts);
}
