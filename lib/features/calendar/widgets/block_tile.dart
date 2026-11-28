import 'package:material_ui/material_ui.dart';

import '../../../core/theme.dart';
import '../../../core/time_utils.dart';
import '../../../data/models.dart';

/// タイムライン上の1つの予定。
///
/// - fixed: 赤枠＋鍵アイコン（ずらせない）
/// - flex : 柔らかい塗り＋左のアクセント（ずらせる）
class BlockTile extends StatelessWidget {
  const BlockTile({
    super.key,
    required this.block,
    required this.height,
    this.isCurrent = false,
    this.badge,
    this.lifted = false,
  });

  final Block block;
  final double height;
  final bool isCurrent;
  final Widget? badge;

  /// ドラッグ中で持ち上がっている状態。
  final bool lifted;

  @override
  Widget build(BuildContext context) {
    final neo = context.neo;
    final fixed = block.isFixed;
    final accent = fixed ? neo.fixed : neo.flexColor(block.colorValue);
    final done = block.isDone;
    final compact = height < 46;
    final tiny = height < 24;

    final titleStyle = TextStyle(
      fontSize: tiny ? 10.5 : (compact ? 12 : 13.5),
      fontWeight: FontWeight.w600,
      height: 1.2,
      color: neo.ink,
      decoration: done ? TextDecoration.lineThrough : null,
    );
    final timeStyle = TextStyle(
      fontSize: tiny ? 10 : 11,
      color: neo.subtle,
      height: 1.2,
    );

    final icons = <Widget>[
      ?badge,
      if (fixed) Icon(Icons.lock_rounded, size: 14, color: neo.fixed),
      if (done) Icon(Icons.check_circle_rounded, size: 14, color: accent),
    ];

    final content = compact
        ? Row(
            children: [
              Expanded(
                child: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(text: block.title, style: titleStyle),
                      TextSpan(text: '  ${hm(block.start)}', style: timeStyle),
                    ],
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              ...icons,
            ],
          )
        : Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text(
                      block.title,
                      style: titleStyle,
                      maxLines: height > 70 ? 2 : 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  ...icons,
                ],
              ),
              const SizedBox(height: 2),
              Text(
                '${formatRange(block.start, block.end)}'
                '${fixed ? '' : '  ·  ずらせる'}',
                style: timeStyle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          );

    return Opacity(
      opacity: done ? 0.5 : 1,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        height: height,
        decoration: BoxDecoration(
          color: fixed
              ? neo.fixedFill
              : Color.alphaBlend(
                  accent.withValues(alpha: 0.16),
                  neo.timelineBg,
                ),
          borderRadius: BorderRadius.circular(10),
          border: fixed
              ? Border.all(color: neo.fixed, width: 2)
              : Border(left: BorderSide(color: accent, width: 4)),
          boxShadow: [
            if (lifted)
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.25),
                blurRadius: 12,
                offset: const Offset(0, 4),
              )
            else if (isCurrent)
              BoxShadow(color: accent.withValues(alpha: 0.35), blurRadius: 10),
          ],
        ),
        padding: EdgeInsets.fromLTRB(
          8,
          tiny ? 0 : (compact ? 2 : 6),
          6,
          tiny ? 0 : (compact ? 2 : 4),
        ),
        child: ClipRect(
          child: OverflowBox(
            alignment: compact ? Alignment.centerLeft : Alignment.topLeft,
            maxHeight: double.infinity,
            child: content,
          ),
        ),
      ),
    );
  }
}
