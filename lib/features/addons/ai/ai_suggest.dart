import '../../../core/time_utils.dart';
import '../../../data/models.dart';
import 'ai_models.dart';

// ホームの「AIのおすすめ」。予定から決まりごとで作る（AI は呼ばない・使用量は減らない）。
// タップすると AI の入力欄に依頼文が入り、送るかどうかはユーザーが決める。
// 「AIで更新」を押すと、AI が考えたおすすめに置き換わる。

const _dayStartHour = 8;
const _dayEndHour = 22;
const _longRunMinutes = 150;
const _max = 3;

List<AiSuggestion> ruleSuggestions({
  required DateTime day,
  required DateTime now,
  required List<Block> blocks,
  int inboxCount = 0,
  AiTone tone = AiTone.soft,
}) {
  final d = dateOnly(day);
  if (d.isBefore(dateOnly(now))) return const [];
  final stoic = tone == AiTone.stoic;
  final isToday = isSameDay(d, now);
  final out = <AiSuggestion>[];
  final timed = [...blocks]..sort((a, b) => a.start.compareTo(b.start));

  // 長く続く予定のあとの休憩（前の日から続く予定は数えない）
  final runEnd = _longRunEnd(timed.where((b) => !b.start.isBefore(d)).toList());
  if (runEnd != null &&
      (!isToday || runEnd.isAfter(now)) &&
      _isFree(timed, runEnd, 15)) {
    out.add(
      AiSuggestion(
        id: 'break',
        icon: 'leaf',
        text: stoic
            ? '${hm(runEnd)}まで予定が続く。そのあと15分、リカバリーを入れよう。'
            : '${hm(runEnd)}まで予定が続きます。そのあと15分、ひと息つきませんか？',
        prompt: stoic
            ? '${hm(runEnd)}から15分のリカバリーを入れて'
            : '${hm(runEnd)}から15分の休憩を入れて',
      ),
    );
  }

  // 受信箱の ToDo を空き時間へ
  var from = d.add(const Duration(hours: _dayStartHour));
  if (isToday && now.isAfter(from)) from = ceilTo(now);
  final to = d.add(const Duration(hours: _dayEndHour));
  final slot = from.isBefore(to) ? _firstFree(timed, from, to, 60) : null;
  if (inboxCount > 0 && slot != null) {
    out.add(
      AiSuggestion(
        id: 'inbox',
        icon: 'calendar',
        text: stoic
            ? '受信箱に$inboxCount件。期限の近いものから積もう。'
            : '受信箱のToDoが$inboxCount件あります。空き時間に並べますか？',
        prompt: '受信箱のToDoを、期限の近いものから${isToday ? '今日' : _label(d)}の空き時間に入れて',
      ),
    );
  } else if (slot != null) {
    final m = slot.$2.difference(slot.$1).inMinutes;
    out.add(
      AiSuggestion(
        id: 'free',
        icon: 'calendar',
        text: stoic
            ? '${hm(slot.$1)}–${hm(slot.$2)} が空いている（$m分）。タスクを積もう。'
            : '${hm(slot.$1)}〜${hm(slot.$2)}が空いています（$m分）。やることを入れますか？',
        prompt:
            '${isToday ? '今日' : _label(d)}の${hm(slot.$1)}から${m > 120 ? 120 : m}分で、',
      ),
    );
  }

  // AI の予定もずらせる予定もまだない日
  if (!timed.any((b) => b.isFlex)) {
    out.add(
      AiSuggestion(
        id: 'plan',
        icon: 'bulb',
        text: stoic
            ? '空き時間は、放っておけば消える。やることを送れば、15分単位で組み込む。'
            : 'やりたいことを送ると、${isToday ? '今日の' : ''}空き時間に15分単位で組み立てます。',
        prompt: '${isToday ? '今日' : _label(d)}やりたいこと：',
      ),
    );
  }

  return out.take(_max).toList();
}

/// 隙間なく（15分未満の間隔で）続く予定のうち、[_longRunMinutes] 以上続く最初のかたまりの終わり。
DateTime? _longRunEnd(List<Block> sorted) {
  DateTime? runStart;
  DateTime? runEnd;
  for (final b in sorted) {
    if (runEnd != null && b.start.difference(runEnd).inMinutes < 15) {
      if (b.end.isAfter(runEnd)) runEnd = b.end;
    } else {
      if (runStart != null &&
          runEnd != null &&
          runEnd.difference(runStart).inMinutes >= _longRunMinutes) {
        return runEnd;
      }
      runStart = b.start;
      runEnd = b.end;
    }
  }
  return runStart != null &&
          runEnd != null &&
          runEnd.difference(runStart).inMinutes >= _longRunMinutes
      ? runEnd
      : null;
}

bool _isFree(List<Block> blocks, DateTime start, int minutes) {
  final end = start.add(Duration(minutes: minutes));
  return !blocks.any((b) => b.overlaps(start, end));
}

(DateTime, DateTime)? _firstFree(
  List<Block> sorted,
  DateTime from,
  DateTime to,
  int minMinutes,
) {
  var cursor = from;
  for (final b in sorted) {
    if (!b.end.isAfter(cursor)) continue;
    if (!b.start.isBefore(to)) break;
    if (b.start.difference(cursor).inMinutes >= minMinutes) {
      return (cursor, b.start);
    }
    if (b.end.isAfter(cursor)) cursor = b.end;
  }
  return to.difference(cursor).inMinutes >= minMinutes ? (cursor, to) : null;
}

String _label(DateTime d) => '${d.month}月${d.day}日';
