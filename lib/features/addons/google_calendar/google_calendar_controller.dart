import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/env.dart';
import '../../../core/google_sign_in_init.dart';
import '../../../core/messenger.dart';
import '../../../core/time_utils.dart';
import '../../../data/change_set.dart';
import '../../../data/providers.dart';
import '../addon_registry.dart';
import '../ai/ai_providers.dart';
import 'google_calendar_remote.dart';
import 'google_calendar_sync.dart';

/// Googleカレンダーの予定の読み書きに必要な権限。
const googleCalendarScopes = [
  'https://www.googleapis.com/auth/calendar.calendarlist.readonly',
  'https://www.googleapis.com/auth/calendar.events',
];

/// 同期する期間（今日を基準に）。
const _syncPastDays = 7;
const _syncFutureDays = 60;

/// アドオンの設定（Firestore の addonSettings/google_calendar.config）。
class GoogleCalendarConfig {
  const GoogleCalendarConfig({
    this.account,
    this.calendars = const [],
    this.lastSync,
  });

  /// 接続しているGoogleアカウントのメールアドレス。未接続なら null。
  final String? account;

  /// 取り込むカレンダーのID。
  final List<String> calendars;
  final DateTime? lastSync;

  bool get connected => account != null;

  factory GoogleCalendarConfig.fromMap(Map<String, Object?>? m) {
    if (m == null) return const GoogleCalendarConfig();
    final last = m['lastSync'];
    return GoogleCalendarConfig(
      account: m['account'] as String?,
      calendars: [...?(m['calendars'] as List?)?.whereType<String>()],
      lastSync: last is String ? DateTime.tryParse(last) : null,
    );
  }
}

final googleCalendarConfigProvider = Provider<GoogleCalendarConfig>((ref) {
  final all = ref.watch(addonConfigProvider).value ?? const {};
  return GoogleCalendarConfig.fromMap(all[googleCalendarAddonId]);
});

/// この端末でGoogleカレンダー連携を使えるか（iPhone版で、クライアントIDが設定済み）。
final googleCalendarSupportedProvider = Provider<bool>(
  (ref) =>
      !kIsWeb &&
      defaultTargetPlatform == TargetPlatform.iOS &&
      Env.googleIosClientId.isNotEmpty,
);

/// Googleカレンダー連携を使える有料プラン（ミニ以上）に入っているか。
/// プランの確認中・確認できないときは false（同期しない）。
final googleCalendarEntitledProvider = Provider<bool>(
  (ref) => ref.watch(aiStatusProvider).value?.plan.hasGoogleCalendar ?? false,
);

/// 自動同期・Googleへの反映をしてよいか（iPhone版・アドオンが有効・接続済み・有料プラン）。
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

  /// 権限を確認・要求して接続する。接続したアカウントのメールアドレスを返す。
  Future<String> connect() async {
    await ensureGoogleSignInInitialized();
    final account =
        await _google.attemptLightweightAuthentication() ??
        await _google.authenticate(scopeHint: googleCalendarScopes);
    await account.authorizationClient.authorizeScopes(googleCalendarScopes);
    return account.email;
  }

  /// 画面を出さずにアクセストークンを得る。得られなければ null。
  Future<String?> token() async {
    await ensureGoogleSignInInitialized();
    final account = await _google.attemptLightweightAuthentication();
    if (account == null) return null;
    final authz = await account.authorizationClient.authorizationForScopes(
      googleCalendarScopes,
    );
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
  return HttpGoogleCalendarRemote(accessToken: auth.token);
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

  /// Googleアカウントを接続し、メインのカレンダーを取り込む設定にして同期する。
  Future<void> connect() async {
    _requirePlan();
    final email = await ref.read(googleCalendarAuthorizerProvider).connect();
    final calendars = await _remote.listCalendars();
    final primary = calendars.where((c) => c.primary).map((c) => c.id);
    final next = GoogleCalendarConfig(
      account: email,
      calendars: config.calendars.isEmpty ? primary.toList() : config.calendars,
    );
    await _saveConfig({'account': next.account, 'calendars': next.calendars});
    await syncNow(using: next);
  }

  /// 接続を解除し、取り込んだ予定を NeoCalendar から消す（Googleには残る）。
  Future<void> disconnect() async {
    await ref.read(googleCalendarAuthorizerProvider).disconnect();
    await _removeImported();
    await _saveConfig({'account': null, 'lastSync': null});
  }

  Future<void> setCalendarSelected(String calendarId, bool selected) async {
    _requirePlan();
    final ids = {...config.calendars};
    selected ? ids.add(calendarId) : ids.remove(calendarId);
    final next = GoogleCalendarConfig(
      account: config.account,
      calendars: ids.toList(),
    );
    await _saveConfig({'calendars': next.calendars});
    await syncNow(using: next);
  }

  Future<List<GCalendar>> listCalendars() => _remote.listCalendars();

  /// 起動時・アプリに戻ったときに呼ぶ。1分以内の連続実行はしない。
  Future<void> autoSync() async {
    if (!active) return;
    final now = DateTime.now();
    if (_lastAutoSync != null &&
        now.difference(_lastAutoSync!) < const Duration(minutes: 1)) {
      return;
    }
    _lastAutoSync = now;
    try {
      await syncNow();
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

    final events = <String, List<GEvent>>{};
    for (final id in selected) {
      events[id] = await _remote.listEvents(id, from, to);
    }
    final existing = (await repo.getBlocks(
      from,
      to,
    )).where((b) => b.addonId == googleCalendarAddonId).toList();
    final changes = planGoogleSync(
      existing: existing,
      events: events,
      selected: selected,
    );
    // 取り込みは Google への書き戻しが起きないよう、リポジトリに直接反映する
    if (!changes.isEmpty) await repo.apply(changes);
    await _saveConfig({
      'lastSync': ref.read(clockProvider)().toIso8601String(),
    });
    return changes.upsertBlocks.length + changes.deleteBlockIds.length;
  }

  Future<void> _removeImported() async {
    final repo = ref.read(repositoryProvider);
    final today = dateOnly(ref.read(clockProvider)());
    final blocks = await repo.getBlocks(
      addDays(today, -365),
      addDays(today, 366),
    );
    final ids = [
      for (final b in blocks)
        if (b.addonId == googleCalendarAddonId) b.id,
    ];
    if (ids.isNotEmpty) await repo.apply(ChangeSet(deleteBlockIds: ids));
  }

  /// NeoCalendar で予定を変えたあとに呼ばれ、Googleの予定にも反映する。
  void onApplied(ChangeSet applied, ChangeSet inverse) {
    if (!active) return;
    final push = planGooglePush(applied, inverse);
    if (push.isEmpty) return;
    unawaited(_push(push));
  }

  Future<void> _push(GooglePush push) async {
    try {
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
      showGlobalMessage(
        e.forbidden
            ? 'このGoogleカレンダーは閲覧のみのため、変更を反映できませんでした'
            : e.needsReauth
            ? 'Googleカレンダーに反映できませんでした。アドオンの画面で接続し直してください'
            : 'Googleカレンダーに反映できませんでした（${e.message}）',
      );
      // Google側の状態に戻す
      unawaited(syncNow().catchError((_) => 0));
    } catch (e) {
      showGlobalMessage('Googleカレンダーに反映できませんでした');
    }
  }
}

final googleCalendarControllerProvider = Provider<GoogleCalendarController>(
  GoogleCalendarController.new,
);

/// Googleの予定を消すときの確認の文言。
const googleDeleteWarning = 'この予定はGoogleカレンダーからも削除されます。';

/// 予定がGoogleカレンダーから取り込んだものかを示す小さな表示。
class GoogleEventLabel extends StatelessWidget {
  const GoogleEventLabel({super.key});

  @override
  Widget build(BuildContext context) {
    return const Text(
      'Googleカレンダーの予定です。変更するとGoogleカレンダーにも反映されます。',
      style: TextStyle(fontSize: 12, color: Color(0xFF80868B)),
    );
  }
}
