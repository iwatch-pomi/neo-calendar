import 'package:intl/intl.dart';

/// アプリ全体の時間設定（MVPでは定数）。
class TimeSettings {
  const TimeSettings._();

  /// 一括ずらしで「その日」に収める上限（翌0:00）。
  static const dayEndHour = 24;

  /// 「明日へ回す」「明日に入れる」で探し始める時刻。
  static const morningHour = 9;

  /// 「空き時間にまとめて入れる」で使う作業時間の終わり。
  static const workEndHour = 20;

  /// ドラッグ時の吸着単位。
  static const snapMinutes = 5;
}

DateTime dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

DateTime addDays(DateTime d, int days) =>
    DateTime(d.year, d.month, d.day + days, d.hour, d.minute);

DateTime dayEndOf(DateTime day) =>
    DateTime(day.year, day.month, day.day, TimeSettings.dayEndHour);

DateTime morningOf(DateTime day) =>
    DateTime(day.year, day.month, day.day, TimeSettings.morningHour);

DateTime workEndOf(DateTime day) =>
    DateTime(day.year, day.month, day.day, TimeSettings.workEndHour);

bool isSameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

/// 週の始まり。[firstWeekday] は [DateTime.monday] か [DateTime.sunday]。
DateTime weekStart(DateTime d, {int firstWeekday = DateTime.monday}) {
  final diff = (d.weekday - firstWeekday) % 7;
  return DateTime(d.year, d.month, d.day - diff);
}

DateTime snapTo(DateTime d, {int minutes = TimeSettings.snapMinutes}) {
  final total = d.hour * 60 + d.minute + (d.second >= 30 ? 1 : 0);
  final snapped = (total / minutes).round() * minutes;
  return DateTime(d.year, d.month, d.day).add(Duration(minutes: snapped));
}

/// 次のきりの良い時刻（5分単位で切り上げ）。
DateTime ceilTo(DateTime d, {int minutes = TimeSettings.snapMinutes}) {
  final base = DateTime(d.year, d.month, d.day, d.hour, d.minute);
  final r = base.minute % minutes;
  if (r == 0 && !d.isAfter(base)) return base;
  return base.add(Duration(minutes: r == 0 ? minutes : minutes - r));
}

final _hm = DateFormat('H:mm');
String hm(DateTime d) => _hm.format(d);

String formatRange(DateTime s, DateTime e) => '${hm(s)}–${hm(e)}';

String formatDuration(Duration d) {
  final h = d.inHours;
  final m = d.inMinutes % 60;
  if (h == 0) return '$m分';
  if (m == 0) return '$h時間';
  return '$h時間$m分';
}

String formatDay(DateTime d) => DateFormat('M月d日(E)', 'ja').format(d);
String formatDayShort(DateTime d) => '${d.day}';
String formatDayShortWithWeekday(DateTime d) =>
    DateFormat('M/d(E)', 'ja').format(d);
String formatLongDate(DateTime d) => DateFormat('y年M月d日 EEEE', 'ja').format(d);
String formatMonth(DateTime d) => '${d.year}年${d.month}月';

/// 週の期間（例：12月1日〜7日、11月30日〜12月6日）。[start] は週の初日。
/// [short] なら「12/1〜12/7」。
String formatWeekRange(DateTime start, {bool short = false}) {
  final end = addDays(start, 6);
  if (short) return '${start.month}/${start.day}〜${end.month}/${end.day}';
  return start.month == end.month
      ? '${start.month}月${start.day}日〜${end.day}日'
      : '${start.month}月${start.day}日〜${end.month}月${end.day}日';
}

String formatWeekday(DateTime d) => DateFormat('E', 'ja').format(d);
String formatDateTime(DateTime d) => DateFormat('M/d(E) H:mm', 'ja').format(d);
