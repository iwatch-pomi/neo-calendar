import 'package:material_ui/material_ui.dart';

import '../../../core/event_tint.dart';
import '../../../core/theme.dart';
import '../../../core/time_utils.dart';
import '../../../data/models.dart';

/// 予定1件のカード（ホームのリスト・カレンダーの予定一覧で共通）。
///
/// - ずらせない予定：白＋薄いグレーの枠、「（固定）」
/// - ずらせる予定：ごく薄いグリーン（進行中は緑のチェック）
/// - 完了した予定：ごく薄い水色＋グレーのチェック
class EventCard extends StatelessWidget {
  const EventCard({
    super.key,
    required this.block,
    required this.now,
    this.addonIcon,
    this.onTap,
    this.showTime = false,
  });

  final Block block;
  final DateTime now;

  /// アドオンが作った予定のアイコン。
  final IconData? addonIcon;
  final VoidCallback? onTap;

  /// カードの中に時間帯も出すか（左に時刻の列がない場所で使う）。
  final bool showTime;

  bool get _isCurrent =>
      !block.start.isAfter(now) && block.end.isAfter(now) && !block.isDone;

  @override
  Widget build(BuildContext context) {
    final neo = context.neo;
    final b = block;
    // 色の指定がある予定（ルーティンなど）は、アイコンもその色にする
    final tinted = BlockTint.decode(b.colorValue)?.tint.color;
    final (icon, iconColor) = switch (b) {
      _ when b.isDone => (Icons.check_circle_rounded, const Color(0xFF9AA0A6)),
      _ when addonIcon != null => (addonIcon!, tinted ?? neo.subtle),
      _ when b.isFixed => (
        Icons.event_available_outlined,
        tinted ?? neo.subtle,
      ),
      _ when _isCurrent => (Icons.check_circle_rounded, neo.eventAccent(b)),
      _ => (Icons.radio_button_unchecked_rounded, neo.eventAccent(b)),
    };
    final sub = [
      if (b.isFixed) '（固定）',
      if (showTime) formatRange(b.start, b.end),
    ].join(' ');

    final card = Material(
      color: neo.eventFill(b),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(neo.r(14)),
        side: BorderSide(color: neo.eventBorder(b)),
      ),
      child: InkWell(
        customBorder: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(neo.r(14)),
        ),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 13, 14, 13),
          child: Row(
            children: [
              Icon(icon, size: 22, color: iconColor),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      b.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15,
                        height: 1.3,
                        fontWeight: FontWeight.w500,
                        color: b.isDone ? neo.subtle : neo.ink,
                      ),
                    ),
                    if (sub.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        sub,
                        style: TextStyle(fontSize: 12, color: neo.subtle),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                formatDuration(b.duration),
                style: TextStyle(fontSize: 12, color: neo.subtle),
              ),
            ],
          ),
        ),
      ),
    );
    final opacity = b.isDone ? 1.0 : neo.eventOpacity(b);
    return opacity < 1 ? Opacity(opacity: opacity, child: card) : card;
  }
}
