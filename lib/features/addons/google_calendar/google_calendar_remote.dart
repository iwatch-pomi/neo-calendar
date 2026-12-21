import 'dart:convert';

import 'package:http/http.dart' as http;

/// Googleカレンダーの1つのカレンダー。
class GCalendar {
  const GCalendar({
    required this.id,
    required this.name,
    this.primary = false,
    this.writable = true,
  });

  final String id;
  final String name;
  final bool primary;

  /// 予定を書き換えられるか（閲覧だけ共有されたカレンダーは false）。
  final bool writable;
}

/// Googleカレンダーの予定。
///
/// 終日の予定（[allDay]）は、[start] がその日の0時、[end] が最後の日の翌日0時。
class GEvent {
  const GEvent({
    required this.id,
    required this.calendarId,
    required this.title,
    required this.start,
    required this.end,
    this.description = '',
    this.neoBlockId,
    this.allDay = false,
  });

  final String id;
  final String calendarId;
  final String title;
  final DateTime start;
  final DateTime end;
  final String description;
  final bool allDay;

  /// ラボカレから追加した予定なら、元の予定（ブロック）の ID。
  final String? neoBlockId;
}

/// Google の予定に、ラボカレの予定の ID を残しておく項目（extendedProperties.private）。
const neoBlockIdProperty = 'neocalendarBlockId';

class GoogleCalendarException implements Exception {
  const GoogleCalendarException(this.statusCode, this.message);
  final int statusCode;
  final String message;

  /// 再接続（権限の付与）が必要なエラーか。
  bool get needsReauth => statusCode == 401;

  /// 閲覧だけのカレンダーなど、書き込みが許されていないエラーか。
  bool get forbidden => statusCode == 403;

  /// カレンダーが見つからない（別のアカウントのカレンダー・削除されたカレンダー）。
  bool get calendarGone => statusCode == 404 || statusCode == 410;

  @override
  String toString() => 'GoogleCalendarException($statusCode): $message';
}

/// Googleカレンダーとのやり取り。テストでは偽物に差し替える。
abstract class GoogleCalendarRemote {
  Future<List<GCalendar>> listCalendars();

  /// [from]〜[to] に重なる予定（終日の予定も含む。繰り返しは1回ずつに展開）。
  Future<List<GEvent>> listEvents(
    String calendarId,
    DateTime from,
    DateTime to,
  );

  /// 予定を更新する。削除済み（cancelled）の予定も元に戻る。
  Future<void> updateEvent(
    String calendarId,
    String eventId, {
    required String title,
    required DateTime start,
    required DateTime end,
    required String description,
  });

  Future<void> deleteEvent(String calendarId, String eventId);

  /// 予定を追加し、Google の予定の ID を返す。[neoBlockId] は元の予定の ID。
  Future<String> insertEvent(
    String calendarId, {
    required String title,
    required DateTime start,
    required DateTime end,
    required String description,
    required String neoBlockId,
  });
}

/// Google Calendar API v3 を HTTP で呼ぶ実装。
class HttpGoogleCalendarRemote implements GoogleCalendarRemote {
  HttpGoogleCalendarRemote({required this.accessToken, http.Client? client})
    : _client = client ?? http.Client();

  /// アクセストークンを返す。接続されていなければ null。
  final Future<String?> Function() accessToken;
  final http.Client _client;

  static const _base = 'https://www.googleapis.com/calendar/v3';

  Future<Map<String, String>> _headers() async {
    final token = await accessToken();
    if (token == null) {
      throw const GoogleCalendarException(401, 'Googleアカウントが接続されていません');
    }
    return {
      'Authorization': 'Bearer $token',
      'Content-Type': 'application/json; charset=utf-8',
    };
  }

  Never _fail(http.Response r) {
    var message = r.reasonPhrase ?? 'エラー';
    try {
      final body = jsonDecode(r.body) as Map<String, dynamic>;
      message = (body['error'] as Map?)?['message'] as String? ?? message;
    } catch (_) {}
    throw GoogleCalendarException(r.statusCode, message);
  }

  @override
  Future<List<GCalendar>> listCalendars() async {
    final result = <GCalendar>[];
    String? pageToken;
    do {
      final uri = Uri.parse('$_base/users/me/calendarList').replace(
        queryParameters: {'maxResults': '250', 'pageToken': ?pageToken},
      );
      final r = await _client.get(uri, headers: await _headers());
      if (r.statusCode != 200) _fail(r);
      final body = jsonDecode(r.body) as Map<String, dynamic>;
      for (final item in (body['items'] as List? ?? const [])) {
        final m = item as Map<String, dynamic>;
        final role = m['accessRole'] as String? ?? 'reader';
        result.add(
          GCalendar(
            id: m['id'] as String,
            name: (m['summaryOverride'] ?? m['summary'] ?? m['id']) as String,
            primary: m['primary'] == true,
            writable: role == 'owner' || role == 'writer',
          ),
        );
      }
      pageToken = body['nextPageToken'] as String?;
    } while (pageToken != null);
    result.sort((a, b) {
      if (a.primary != b.primary) return a.primary ? -1 : 1;
      return a.name.compareTo(b.name);
    });
    return result;
  }

  @override
  Future<List<GEvent>> listEvents(
    String calendarId,
    DateTime from,
    DateTime to,
  ) async {
    final result = <GEvent>[];
    String? pageToken;
    do {
      final uri =
          Uri.parse(
            '$_base/calendars/${Uri.encodeComponent(calendarId)}/events',
          ).replace(
            queryParameters: {
              'timeMin': from.toUtc().toIso8601String(),
              'timeMax': to.toUtc().toIso8601String(),
              'singleEvents': 'true',
              'maxResults': '2500',
              'pageToken': ?pageToken,
            },
          );
      final r = await _client.get(uri, headers: await _headers());
      if (r.statusCode != 200) _fail(r);
      final body = jsonDecode(r.body) as Map<String, dynamic>;
      for (final item in (body['items'] as List? ?? const [])) {
        final e = parseEvent(calendarId, item as Map<String, dynamic>);
        if (e != null) result.add(e);
      }
      pageToken = body['nextPageToken'] as String?;
    } while (pageToken != null);
    return result;
  }

  /// APIの予定を [GEvent] にする。削除済みの予定は null。
  static GEvent? parseEvent(String calendarId, Map<String, dynamic> m) {
    if (m['status'] == 'cancelled') return null;
    final startMap = m['start'] as Map?;
    final endMap = m['end'] as Map?;
    final private = (m['extendedProperties'] as Map?)?['private'] as Map?;
    final id = m['id'] as String;
    final title = (m['summary'] as String?) ?? '（タイトルなし）';
    final description = (m['description'] as String?) ?? '';

    final start = startMap?['dateTime'] as String?;
    final end = endMap?['dateTime'] as String?;
    if (start != null && end != null) {
      return GEvent(
        id: id,
        calendarId: calendarId,
        title: title,
        description: description,
        start: DateTime.parse(start).toLocal(),
        end: DateTime.parse(end).toLocal(),
        neoBlockId: private?[neoBlockIdProperty] as String?,
      );
    }

    // 終日の予定（日付だけ。終わりの日付は含まない）
    final startDate = _parseDate(startMap?['date']);
    if (startDate == null) return null;
    var endDate = _parseDate(endMap?['date']) ?? startDate;
    if (!endDate.isAfter(startDate)) {
      endDate = DateTime(startDate.year, startDate.month, startDate.day + 1);
    }
    return GEvent(
      id: id,
      calendarId: calendarId,
      title: title,
      description: description,
      start: startDate,
      end: endDate,
      allDay: true,
    );
  }

  /// "2026-12-01" をその日の0時（端末の時刻）にする。
  static DateTime? _parseDate(Object? s) {
    if (s is! String) return null;
    final d = DateTime.tryParse(s);
    return d == null ? null : DateTime(d.year, d.month, d.day);
  }

  Uri _eventUri(String calendarId, String eventId) => Uri.parse(
    '$_base/calendars/${Uri.encodeComponent(calendarId)}/events/${Uri.encodeComponent(eventId)}',
  );

  @override
  Future<void> updateEvent(
    String calendarId,
    String eventId, {
    required String title,
    required DateTime start,
    required DateTime end,
    required String description,
  }) async {
    final r = await _client.patch(
      _eventUri(calendarId, eventId),
      headers: await _headers(),
      body: jsonEncode({
        'summary': title,
        'description': description,
        'start': {'dateTime': start.toUtc().toIso8601String()},
        'end': {'dateTime': end.toUtc().toIso8601String()},
        // 削除後に「元に戻す」した場合も、予定を復活させる
        'status': 'confirmed',
      }),
    );
    if (r.statusCode != 200) _fail(r);
  }

  @override
  Future<String> insertEvent(
    String calendarId, {
    required String title,
    required DateTime start,
    required DateTime end,
    required String description,
    required String neoBlockId,
  }) async {
    final r = await _client.post(
      Uri.parse('$_base/calendars/${Uri.encodeComponent(calendarId)}/events'),
      headers: await _headers(),
      body: jsonEncode({
        'summary': title,
        'description': description,
        'start': {'dateTime': start.toUtc().toIso8601String()},
        'end': {'dateTime': end.toUtc().toIso8601String()},
        'extendedProperties': {
          'private': {neoBlockIdProperty: neoBlockId},
        },
      }),
    );
    if (r.statusCode != 200) _fail(r);
    return (jsonDecode(r.body) as Map<String, dynamic>)['id'] as String;
  }

  @override
  Future<void> deleteEvent(String calendarId, String eventId) async {
    final r = await _client.delete(
      _eventUri(calendarId, eventId),
      headers: await _headers(),
    );
    // 既に削除されている場合（404・410）は成功とみなす
    if (r.statusCode != 204 &&
        r.statusCode != 200 &&
        r.statusCode != 404 &&
        r.statusCode != 410) {
      _fail(r);
    }
  }
}
