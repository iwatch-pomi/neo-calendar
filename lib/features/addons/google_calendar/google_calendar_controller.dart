import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/app_platform.dart';
import '../../../core/env.dart';
import '../../../core/event_tint.dart';
import '../../../core/google_sign_in_init.dart';
import '../../../core/messenger.dart';
import '../../../core/time_utils.dart';
import '../../../data/change_set.dart';
import '../../../data/models.dart';
import '../../../data/providers.dart';
import '../addon_registry.dart';
import '../ai/ai_providers.dart';
import 'google_all_day.dart';
import 'google_calendar_remote.dart';
import 'google_calendar_sync.dart';

/// Googleカレンダーの予定を読むだけの権限（「見るだけ」）。
const googleCalendarViewScopes = [
  'https://www.googleapis.com/auth/calendar.calendarlist.readonly',
  'https://www.googleapis.com/auth/calendar.events.readonly',
];

/// Googleカレンダーの予定の読み書きに必要な権限（「編集する」）。
const googleCalendarScopes = [
  'https://www.googleapis.com/auth/calendar.calendarlist.readonly',
  'https://www.googleapis.com/auth/calendar.events',
];

List<String> googleScopesFor(GoogleSyncMode mode) => mode == GoogleSyncMode.edit
    ? googleCalendarScopes
    : googleCalendarViewScopes;

/// 同期する期間（今日を基準に）。
const _syncPastDays = 7;
const _syncFutureDays = 60;

/// アドオンの設定（Firestore の addonSettings/google_calendar.config）。
class GoogleCalendarConfig {
  const GoogleCalendarConfig({
    this.account,
    this.calendars = const [],
    this.lastSync,
    this.mode,
    this.addFilter = GoogleAddFilter.none,
    this.writeCalendar,
    this.importTint = EventTint.standard,
  });

  /// 接続しているGoogleアカウントのメールアドレス。未接続なら null。
  final String? account;

  /// 取り込むカレンダーのID。
  final List<String> calendars;
  final DateTime? lastSync;

  /// 見るだけか、編集するか。まだ選んでいなければ null（そのあいだは見るだけと同じ）。
  final GoogleSyncMode? mode;

  /// 「編集する」のとき、ラボカレで作った予定のどれを Google に追加するか。
  final GoogleAddFilter addFilter;

  /// 予定を追加する Google のカレンダー（null ならメインのカレンダー）。
  final String? writeCalendar;

  /// 取り込んだ Google の予定の色（いつもの色なら、ずらせない予定と同じ白）。
  final EventTint importTint;

  /// 取り込んだ予定に付ける `colorValue`（いつもの色なら null）。
  int? get importColorValue => BlockTint(importTint, TintStrength.normal).value;

  bool get connected => account != null;

  /// Google の予定をラボカレから変えてよいか。
  bool get canEdit => mode == GoogleSyncMode.edit;

  /// 実際に使う「追加する予定」の設定（見るだけなら追加しない）。
  GoogleAddFilter get effectiveAddFilter =>
      canEdit ? addFilter : GoogleAddFilter.none;

  factory GoogleCalendarConfig.fromMap(Map<String, Object?>? m) {
    if (m == null) return const GoogleCalendarConfig();
    final last = m['lastSync'];
    return GoogleCalendarConfig(
      account: m['account'] as String?,
      calendars: [...?(m['calendars'] as List?)?.whereType<String>()],
      lastSync: last is String ? DateTime.tryParse(last) : null,
      mode: GoogleSyncMode.byName(m['mode']),
      addFilter: GoogleAddFilter.byName(m['addFilter']) ?? GoogleAddFilter.none,
      writeCalendar: m['writeCalendar'] as String?,
      importTint: EventTint.byName(m['color']),
    );
  }
}

final googleCalendarConfigProvider = Provider<GoogleCalendarConfig>((ref) {
  final all = ref.watch(addonConfigProvider).value ?? const {};
  return GoogleCalendarConfig.fromMap(all[googleCalendarAddonId]);
});

/// ラボカレから変えられない予定か：「見るだけ」のときに Google から取り込んだ予定。
/// 変えても次の同期で Google の内容に戻ってしまうので、はじめから動かせない・編集できないようにする
/// （完了と通知はラボカレだけの情報なので、変えられる）。
final blockLockedProvider = Provider<bool Function(Block)>((ref) {
  final canEdit = ref.watch(googleCalendarConfigProvider).canEdit;
  return (b) => !canEdit && isImportedFromGoogle(b);
});

/// この端末でGoogleカレンダー連携を使えるか（iPhone版・Android版・Web版で、クライアントIDが設定済み）。
final googleCalendarSupportedProvider = Provider<bool>(
  (ref) => switch (AppPlatform.current) {
    AppPlatform.ios => Env.googleIosClientId.isNotEmpty,
    // Android も Web と同じウェブ クライアントの ID を使う
    AppPlatform.android || AppPlatform.web => Env.googleWebClientId.isNotEmpty,
  },
);

/// Web 版で、Google の確認（アクセストークン）を取り直す必要があるか。
/// Web ではブラウザの決まりで、画面を出さずに取り直せない（1時間ほどで切れる）。
class GoogleWebAuthNeeded extends Notifier<bool> {
  @override
  bool build() => false;

  void set(bool value) => state = value;
}

final googleWebAuthNeededProvider = NotifierProvider<GoogleWebAuthNeeded, bool>(
  GoogleWebAuthNeeded.new,
);

/// Googleカレンダー連携を使える有料プラン（ミニ以上）に入っているか。
/// プランの確認中・確認できないときは false（同期しない）。
final googleCalendarEntitledProvider = Provider<bool>(
  (ref) => ref.watch(aiStatusProvider).value?.plan.hasGoogleCalendar ?? false,
);

/// 自動同期・Googleへの反映をしてよいか（使える端末・アドオンが有効・接続済み・有料プラン）。
/// 接続していない人には、プランを問い合わせない。
final googleCalendarActiveProvider = Provider<bool>(
  (ref) =>
      ref.watch(googleCalendarSupportedProvider) &&
      ref.watch(addonIsEnabledProvider(googleCalendarAddonId)) &&
      ref.watch(googleCalendarConfigProvider).connected &&
      ref.watch(googleCalendarEntitledProvider),
);

/// 有料プランでないときに Googleカレンダー連携を使おうとした。
class GoogleCalendarPlanRequired implements Exception {
  const GoogleCalendarPlanRequired();
  String get message => 'Googleカレンダー連携は有料プランで使えます';
  @override
  String toString() => message;
}

/// Googleアカウントへの接続と、アクセストークンの取得。
class GoogleCalendarAuthorizer {
  GoogleSignIn get _google => GoogleSignIn.instance;

  /// 画面を出さずにアクセストークンを取り直せないか（Web）。
  /// そのときは、ボタンを押したときなどに [connect] で取り直す。
  bool get needsUserGesture => kIsWeb;

  /// 権限を確認・要求して接続する。接続したアカウントのメールアドレスを返す
  /// （Web では分からないので null。カレンダーの一覧から決める）。
  /// 「見るだけ」なら読む権限だけを求める。
  Future<String?> connect(GoogleSyncMode mode) async {
    await ensureGoogleSignInInitialized();
    final scopes = googleScopesFor(mode);
    if (kIsWeb) {
      // Google の小さな画面で許可をもらう（すでに許可していれば、すぐ閉じる）
      await _google.authorizationClient.authorizeScopes(scopes);
      return null;
    }
    final account =
        await _google.attemptLightweightAuthentication() ??
        await _google.authenticate(scopeHint: scopes);
    await account.authorizationClient.authorizeScopes(scopes);
    return account.email;
  }

  /// 画面を出さずにアクセストークンを得る。得られなければ null。
  /// 「見るだけ」でも、前に書き込みの権限をもらっていればそれを使う。
  Future<String?> token(GoogleSyncMode mode) async {
    await ensureGoogleSignInInitialized();
    final GoogleSignInAuthorizationClient client;
    if (kIsWeb) {
      // Web：このページで取ったトークンが残っていて、期限内なら使う
      client = _google.authorizationClient;
    } else {
      final account = await _google.attemptLightweightAuthentication();
      if (account == null) return null;
      client = account.authorizationClient;
    }
    final authz =
        await client.authorizationForScopes(googleScopesFor(mode)) ??
        (mode == GoogleSyncMode.edit
            ? null
            : await client.authorizationForScopes(googleCalendarScopes));
    return authz?.accessToken;
  }

  Future<void> disconnect() async {
    await ensureGoogleSignInInitialized();
    try {
      await _google.disconnect();
    } catch (_) {}
  }
}

final googleCalendarAuthorizerProvider = Provider<GoogleCalendarAuthorizer>(
  (ref) => GoogleCalendarAuthorizer(),
);

final googleCalendarRemoteProvider = Provider<GoogleCalendarRemote>((ref) {
  final auth = ref.watch(googleCalendarAuthorizerProvider);
  return HttpGoogleCalendarRemote(
    accessToken: () => auth.token(
      ref.read(googleCalendarConfigProvider).mode ?? GoogleSyncMode.view,
    ),
  );
});

/// Googleカレンダー連携の操作をまとめたもの。
class GoogleCalendarController {
  GoogleCalendarController(this.ref);
  final Ref ref;

  DateTime? _lastAutoSync;
  Future<int>? _running;

  GoogleCalendarConfig get config => ref.read(googleCalendarConfigProvider);
  GoogleCalendarRemote get _remote => ref.read(googleCalendarRemoteProvider);

  /// アドオンが有効で、アカウントが接続されていて、有料プランに入っているか。
  bool get active => ref.read(googleCalendarActiveProvider);

  void _requirePlan() {
    if (!ref.read(googleCalendarEntitledProvider)) {
      throw const GoogleCalendarPlanRequired();
    }
  }

  Future<void> _saveConfig(Map<String, Object?> values) => ref
      .read(repositoryProvider)
      .setAddonConfig(googleCalendarAddonId, values);

  /// 見るだけか、編集するかを選ぶ。接続済みで「編集する」にするときは、書き込みの権限を求める。
  /// 「見るだけ」にすると、ラボカレから追加した予定とのつながりを外す（Googleには残る）。
  Future<void> setMode(GoogleSyncMode mode) async {
    final current = config;
    if (current.connected && mode == GoogleSyncMode.edit && !current.canEdit) {
      _requirePlan();
      await ref.read(googleCalendarAuthorizerProvider).connect(mode);
    }
    if (mode == GoogleSyncMode.view) await _unlinkAdded();
    await _saveConfig({'mode': mode.name});
  }

  /// Googleアカウントを接続し、メインのカレンダーを取り込む設定にして同期する。
  /// 先に [setMode] で見るだけか編集するかを選んでおく。
  Future<void> connect() async {
    _requirePlan();
    final mode = config.mode ?? GoogleSyncMode.view;
    final email = await ref
        .read(googleCalendarAuthorizerProvider)
        .connect(mode);
    _setWebAuthNeeded(false);
    final calendars = await _remote.listCalendars();
    final ids = {for (final c in calendars) c.id};
    final primary = calendars.where((c) => c.primary).map((c) => c.id);
    // 前に別のアカウントで選んだカレンダーは、このアカウントには無いので外す
    final kept = [
      for (final id in config.calendars)
        if (ids.contains(id)) id,
    ];
    final writeCalendar = ids.contains(config.writeCalendar)
        ? config.writeCalendar
        : null;
    final next = GoogleCalendarConfig(
      // Web ではメールアドレスが分からないので、メインのカレンダーの ID（メールアドレス）にする
      account: email ?? primary.firstOrNull ?? 'Googleアカウント',
      calendars: kept.isEmpty ? primary.toList() : kept,
      mode: mode,
      addFilter: config.addFilter,
      writeCalendar: writeCalendar,
      importTint: config.importTint,
    );
    await _saveConfig({
      'account': next.account,
      'calendars': next.calendars,
      'mode': mode.name,
      'writeCalendar': writeCalendar,
    });
    await syncNow(using: next);
  }

  /// 接続を解除し、取り込んだ予定をラボカレから消す（Googleには残る）。
  /// ラボカレで作って Google に追加した予定は、つながりを外して残す。
  Future<void> disconnect() async {
    await ref.read(googleCalendarAuthorizerProvider).disconnect();
    await _removeImported();
    await _unlinkAdded();
    await _saveConfig({
      'account': null,
      'calendars': null,
      'writeCalendar': null,
      'lastSync': null,
      allDayConfigKey: null,
    });
  }

  /// ラボカレで作った予定のどれを Google に追加するかを変える。
  Future<void> setAddFilter(GoogleAddFilter filter) =>
      _saveConfig({'addFilter': filter.name});

  /// 取り込んだ Google の予定の色を変える。
  /// 取り込み済みの予定も、1件ずつ色を変えていなければ（前の設定の色のままなら）新しい色にする。
  Future<void> setImportTint(EventTint tint) async {
    final before = config.importColorValue;
    final after = BlockTint(tint, TintStrength.normal).value;
    await _saveConfig({'color': tint.name});
    if (before == after) return;
    final recolored = [
      for (final b in await _allBlocks())
        if (isImportedFromGoogle(b) && b.colorValue == before)
          b.copyWith(colorValue: after, clearColorValue: after == null),
    ];
    if (recolored.isNotEmpty) {
      // 色はラボカレの中だけの情報なので、Google には書き戻さない
      await ref
          .read(repositoryProvider)
          .apply(ChangeSet(upsertBlocks: recolored));
    }
  }

  /// 予定を追加する Google のカレンダーを変える。
  Future<void> setWriteCalendar(String calendarId) =>
      _saveConfig({'writeCalendar': calendarId});

  /// 今日以降の、まだ Google に入っていない予定のうち、[filter] で追加するもの。
  Future<List<Block>> pendingAdditions(GoogleAddFilter filter) async {
    final today = dateOnly(ref.read(clockProvider)());
    final blocks = await ref
        .read(repositoryProvider)
        .getBlocks(today, addDays(today, _syncFutureDays));
    return blocks.where(filter.accepts).toList();
  }

  /// 前からある予定を Google に追加する（設定を変えたときに、確かめてから呼ぶ）。
  Future<void> addExisting(List<Block> blocks) async {
    if (!active || !config.canEdit) return;
    await ensureAuthorized();
    await _push(GooglePush(inserts: blocks), rethrowErrors: true);
  }

  Future<void> setCalendarSelected(String calendarId, bool selected) async {
    _requirePlan();
    await ensureAuthorized();
    final ids = {...config.calendars};
    selected ? ids.add(calendarId) : ids.remove(calendarId);
    final c = config;
    final next = GoogleCalendarConfig(
      account: c.account,
      calendars: ids.toList(),
      lastSync: c.lastSync,
      mode: c.mode,
      addFilter: c.addFilter,
      writeCalendar: c.writeCalendar,
      importTint: c.importTint,
    );
    await _saveConfig({'calendars': next.calendars});
    await syncNow(using: next);
  }

  Future<List<GCalendar>> listCalendars() => _remote.listCalendars();

  GoogleCalendarAuthorizer get _authorizer =>
      ref.read(googleCalendarAuthorizerProvider);

  GoogleSyncMode get _mode => config.mode ?? GoogleSyncMode.view;

  void _setWebAuthNeeded(bool value) {
    if (_authorizer.needsUserGesture) {
      ref.read(googleWebAuthNeededProvider.notifier).set(value);
    }
  }

  /// Web で、Google の確認が切れていたら取り直す（ボタンを押したときに呼ぶ）。
  /// iPhone・Android では何もしない（必要なときに画面を出さずに取り直せる）。
  Future<void> ensureAuthorized() async {
    final auth = _authorizer;
    if (!auth.needsUserGesture || !config.connected) return;
    if (await auth.token(_mode) != null) return;
    await auth.connect(_mode);
    _setWebAuthNeeded(false);
  }

  /// 「Googleと同期する」ボタン（Web）。確認を取り直してから同期する。
  Future<int> reauthorizeAndSync() async {
    _requirePlan();
    await _authorizer.connect(_mode);
    _setWebAuthNeeded(false);
    return syncNow();
  }

  /// 起動時・アプリに戻ったときに呼ぶ。1分以内の連続実行はしない。
  Future<void> autoSync() async {
    if (!active) return;
    final now = DateTime.now();
    if (_lastAutoSync != null &&
        now.difference(_lastAutoSync!) < const Duration(minutes: 1)) {
      return;
    }
    _lastAutoSync = now;
    // Web：確認が切れていたら、同期せずに「Googleと同期する」を出す
    if (_authorizer.needsUserGesture &&
        await _authorizer.token(_mode) == null) {
      _setWebAuthNeeded(true);
      return;
    }
    try {
      await syncNow();
    } on GoogleCalendarException catch (e) {
      if (e.needsReauth) _setWebAuthNeeded(true);
      debugPrint('Googleカレンダーの自動同期に失敗しました: $e');
    } catch (e) {
      debugPrint('Googleカレンダーの自動同期に失敗しました: $e');
    }
  }

  /// Googleカレンダーの予定を取り込む。変更した件数を返す。
  /// 設定を保存した直後は [using] で新しい設定を渡す（保存の反映を待たないため）。
  Future<int> syncNow({GoogleCalendarConfig? using}) {
    if (!ref.read(googleCalendarEntitledProvider)) {
      return Future.error(const GoogleCalendarPlanRequired());
    }
    // 同期の途中で設定を変えたときは、今の同期が終わってから新しい設定でやり直す
    // （途中の同期は前の設定で読んでいるので、選んだカレンダーの予定が入らないため）
    final running = _running;
    if (using != null && running != null) {
      return running
          .then<void>((_) {}, onError: (_) {})
          .then((_) => syncNow(using: using));
    }
    return _running ??= _sync(using ?? config)
        .whenComplete(() => _running = null);
  }

  Future<int> _sync(GoogleCalendarConfig config) async {
    if (!config.connected) return 0;
    final repo = ref.read(repositoryProvider);
    final today = dateOnly(ref.read(clockProvider)());
    final from = addDays(today, -_syncPastDays);
    final to = addDays(today, _syncFutureDays);
    final selected = config.calendars.toSet();
    final existing = await repo.getBlocks(from, to);

    // 取り込むカレンダーに加えて、ラボカレから予定を追加したカレンダーも読む
    final fetch = {
      ...selected,
      for (final b in existing)
        if (b.isExternal && !isImportedFromGoogle(b)) ?b.externalCalendarId,
    };
    final events = <String, List<GEvent>>{};
    final allDay = <GEvent>[];
    final missing = <String>{};
    for (final id in fetch) {
      final List<GEvent> list;
      try {
        list = await _remote.listEvents(id, from, to);
      } on GoogleCalendarException catch (e) {
        // アカウントを変えた・カレンダーが消えたなど、もう無いカレンダーは飛ばす
        if (!e.calendarGone) rethrow;
        missing.add(id);
        continue;
      }
      // 終日の予定は予定（ブロック）にせず、日付の上に出すために別に残す
      events[id] = [
        for (final e in list)
          if (!e.allDay) e,
      ];
      if (selected.contains(id)) allDay.addAll(list.where((e) => e.allDay));
    }
    selected.removeAll(missing);
    var changes = planGoogleSync(
      existing: existing,
      events: events,
      selected: selected,
      relink: config.canEdit,
      colorValue: config.importColorValue,
    );
    if (missing.isNotEmpty) changes = _dropMissing(changes, existing, missing);
    // 取り込みは Google への書き戻しが起きないよう、リポジトリに直接反映する
    if (!changes.isEmpty) await repo.apply(changes);
    await _saveConfig({
      'lastSync': ref.read(clockProvider)().toIso8601String(),
      allDayConfigKey: encodeAllDayEvents(allDay),
      if (missing.isNotEmpty) ...{
        'calendars': [
          for (final id in config.calendars)
            if (!missing.contains(id)) id,
        ],
        if (missing.contains(config.writeCalendar)) 'writeCalendar': null,
      },
    });
    return changes.upsertBlocks.length + changes.deleteBlockIds.length;
  }

  /// もう無いカレンダーの予定とのつながりを外す。取り込んだ予定は消し、
  /// ラボカレで作って追加した予定は残す。
  ChangeSet _dropMissing(
    ChangeSet changes,
    List<Block> existing,
    Set<String> missing,
  ) {
    final deletes = {...changes.deleteBlockIds};
    final upserts = {for (final b in changes.upsertBlocks) b.id: b};
    for (final b in existing) {
      if (!b.isExternal || !missing.contains(b.externalCalendarId)) continue;
      if (isImportedFromGoogle(b)) {
        deletes.add(b.id);
        upserts.remove(b.id);
      } else if (!deletes.contains(b.id)) {
        upserts[b.id] = (upserts[b.id] ?? b).withExternal(null, null);
      }
    }
    return ChangeSet(
      upsertBlocks: upserts.values.toList(),
      deleteBlockIds: deletes.toList(),
    );
  }

  Future<List<Block>> _allBlocks() {
    final today = dateOnly(ref.read(clockProvider)());
    return ref
        .read(repositoryProvider)
        .getBlocks(addDays(today, -365), addDays(today, 366));
  }

  Future<void> _removeImported() async {
    final ids = [
      for (final b in await _allBlocks())
        if (b.addonId == googleCalendarAddonId) b.id,
    ];
    if (ids.isNotEmpty) {
      await ref.read(repositoryProvider).apply(ChangeSet(deleteBlockIds: ids));
    }
  }

  /// ラボカレから Google に追加した予定とのつながりを外す（どちらの予定も残る）。
  Future<void> _unlinkAdded() async {
    final unlinked = [
      for (final b in await _allBlocks())
        if (b.isExternal && !isImportedFromGoogle(b))
          b.withExternal(null, null),
    ];
    if (unlinked.isNotEmpty) {
      await ref
          .read(repositoryProvider)
          .apply(ChangeSet(upsertBlocks: unlinked));
    }
  }

  /// 「見るだけ」のとき、Google の予定を変える操作を取り消す。
  /// 取り消したら true（画面にはそのことを知らせる）。
  Future<bool> revertIfViewOnly(ChangeSet applied, ChangeSet inverse) async {
    final c = config;
    if (!c.connected || c.canEdit) return false;
    final push = planGooglePush(applied, inverse);
    if (push.updates.isEmpty && push.deletes.isEmpty) return false;
    await _restore(push, inverse);
    showGlobalMessage(googleViewOnlyMessage);
    return true;
  }

  /// Google の予定への変更を、ラボカレの中で元に戻す。
  Future<void> _restore(GooglePush push, ChangeSet inverse) async {
    final before = {for (final b in inverse.upsertBlocks) b.id: b};
    final restore = [
      for (final b in push.updates) ?before[b.id],
      ...push.deletes,
    ];
    final created = [
      for (final b in push.updates)
        if (before[b.id] == null) b.id,
    ];
    await ref
        .read(repositoryProvider)
        .apply(ChangeSet(upsertBlocks: restore, deleteBlockIds: created));
  }

  /// ラボカレで予定を変えたあとに呼ばれ、Googleの予定にも反映する。
  void onApplied(ChangeSet applied, ChangeSet inverse) {
    final c = config;
    if (!active || !c.canEdit) return;
    final push = planGooglePush(
      applied,
      inverse,
      addFilter: c.effectiveAddFilter,
    );
    if (push.isEmpty) return;
    unawaited(
      _authorizer.needsUserGesture ? _pushOnWeb(push, inverse) : _push(push),
    );
  }

  /// Web：確認が切れていたら、その場で取り直してから反映する。
  /// 取り直せなければ、Google の予定への変更を元に戻して知らせる。
  Future<void> _pushOnWeb(GooglePush push, ChangeSet inverse) async {
    try {
      await ensureAuthorized();
    } catch (e) {
      debugPrint('Googleの確認を取り直せませんでした: $e');
    }
    if (await _authorizer.token(_mode) == null) {
      _setWebAuthNeeded(true);
      if (push.updates.isNotEmpty || push.deletes.isNotEmpty) {
        await _restore(
          GooglePush(updates: push.updates, deletes: push.deletes),
          inverse,
        );
      }
      showGlobalMessage(googleWebReauthMessage);
      return;
    }
    await _push(push);
  }

  Future<void> _push(GooglePush push, {bool rethrowErrors = false}) async {
    try {
      if (push.inserts.isNotEmpty) await _insert(push.inserts);
      for (final b in push.updates) {
        await _remote.updateEvent(
          b.externalCalendarId!,
          b.externalId!,
          title: b.title,
          start: b.start,
          end: b.end,
          description: b.note,
        );
      }
      for (final b in push.deletes) {
        await _remote.deleteEvent(b.externalCalendarId!, b.externalId!);
      }
    } on GoogleCalendarException catch (e) {
      if (e.needsReauth) _setWebAuthNeeded(true);
      showGlobalMessage(
        e.forbidden
            ? 'このGoogleカレンダーは閲覧のみのため、変更を反映できませんでした'
            : e.needsReauth
            ? 'Googleカレンダーに反映できませんでした。アドオンの画面で接続し直してください'
            : 'Googleカレンダーに反映できませんでした（${e.message}）',
      );
      // Google側の状態に戻す
      unawaited(syncNow().catchError((_) => 0));
      if (rethrowErrors) rethrow;
    } catch (e) {
      if (rethrowErrors) rethrow;
      showGlobalMessage('Googleカレンダーに反映できませんでした');
    }
  }

  /// 予定を Google に追加し、ラボカレの予定とつなぐ。
  Future<void> _insert(List<Block> blocks) async {
    final calendarId = await _writeCalendarId();
    final repo = ref.read(repositoryProvider);
    for (final b in blocks) {
      final eventId = await _remote.insertEvent(
        calendarId,
        title: b.title,
        start: b.start,
        end: b.end,
        description: b.note,
        neoBlockId: b.id,
      );
      // 追加しているあいだに変わっていたら、今の内容でつなぎ、Google も合わせる
      final day = dateOnly(b.start);
      final current = (await repo.getBlocks(
        addDays(day, -1),
        addDays(day, 2),
      )).where((x) => x.id == b.id).firstOrNull;
      if (current == null || current.isExternal) continue;
      await repo.apply(
        ChangeSet(upsertBlocks: [current.withExternal(calendarId, eventId)]),
      );
      if (current.title != b.title ||
          current.start != b.start ||
          current.end != b.end ||
          current.note != b.note) {
        await _remote.updateEvent(
          calendarId,
          eventId,
          title: current.title,
          start: current.start,
          end: current.end,
          description: current.note,
        );
      }
    }
  }

  /// 予定を追加するカレンダー（設定がなければ、メインのカレンダー）。
  Future<String> _writeCalendarId() async {
    final chosen = config.writeCalendar;
    final calendars = await _remote.listCalendars();
    if (calendars.any((c) => c.id == chosen && c.writable)) return chosen!;
    return (calendars.where((c) => c.primary).firstOrNull ??
            calendars.where((c) => c.writable).first)
        .id;
  }
}

/// Web で Google の確認が切れていて、変更を反映できなかったときの文言。
const googleWebReauthMessage =
    'Googleの確認の期限が切れていたため、Googleカレンダーの予定は変えられませんでした。'
    '画面の上の「Googleと同期する」を押してから、もう一度お試しください';

/// 「見るだけ」のときに Google の予定を変えようとしたときの文言。
const googleViewOnlyMessage =
    'Googleカレンダーの予定は「見るだけ」の設定です。変えるには、アドオンの設定で「編集する」を選んでください';

final googleCalendarControllerProvider = Provider<GoogleCalendarController>(
  GoogleCalendarController.new,
);

/// Googleの予定を消すときの確認の文言。
const googleDeleteWarning = 'この予定はGoogleカレンダーからも削除されます。';

/// 予定がGoogleカレンダーの予定（取り込んだもの・追加したもの）であることを示す小さな表示。
class GoogleEventLabel extends ConsumerWidget {
  const GoogleEventLabel({super.key, this.added = false});

  /// ラボカレで作って Google に追加した予定か。
  final bool added;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final canEdit = ref.watch(googleCalendarConfigProvider).canEdit;
    return Text(
      added
          ? 'Googleカレンダーにも追加した予定です。変更するとGoogleカレンダーにも反映されます。'
          : canEdit
          ? 'Googleカレンダーの予定です。変更するとGoogleカレンダーにも反映されます。'
          : 'Googleカレンダーの予定です（見るだけ）。変えるには、アドオンの設定で「編集する」を選んでください。',
      style: const TextStyle(fontSize: 12, color: Color(0xFF80868B)),
    );
  }
}
