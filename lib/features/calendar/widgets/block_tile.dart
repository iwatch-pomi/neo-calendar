import 'package:material_ui/material_ui.dart';

import '../../../core/theme.dart';
import '../../../core/time_utils.dart';
import '../../../core/widgets.dart';
import '../../../data/models.dart';

/// 予定の種類に応じたアイコン（アドオンの予定ならアドオンのアイコン）。
IconData blockIcon(Block block, {IconData? addonIcon}) {
  if (block.isDone) return Icons.check_rounded;
  if (addonIcon != null) return addonIcon;
  return block.isFixed ? Icons.event_busy_rounded : Icons.task_alt_rounded;
}

/// タイムライン上の1つの予定。
///
/// - fixed: 淡い赤の塗り＋細い赤枠＋「（固定）」（ずらせない）
/// - flex : 淡い色の塗り＋アイコン（ずらせる）
class BlockTile extends StatelessWidget {
  const BlockTile({
    super.key,
    required this.block,
    required this.height,
    this.isCurrent = false,
    this.addonIcon,
    this.lifted = false,
  });

  final Block block;
  final double height;
  final bool isCurrent;

  /// アドオンが作った予定の場合のアイコン。
  final IconData? addonIcon;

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
    final icon = blockIcon(block, addonIcon: addonIcon);

    final titleStyle = TextStyle(
      fontSize: tiny ? 10.5 : (compact ? 12 : 13.5),
      fontWeight: FontWeight.w700,
      height: 1.2,
      color: fixed ? neo.fixed : neo.ink,
      decoration: done ? TextDecoration.lineThrough : null,
    );
    final subStyle = TextStyle(
      fontSize: tiny ? 10 : 11,
      color: neo.subtle,
      height: 1.2,
    );
    final fixedLabel = TextSpan(
      text: '（固定）',
      style: subStyle.copyWith(color: neo.fixed, fontWeight: FontWeight.w600),
    );

    final Widget content;
    if (compact) {
      content = Row(
        children: [
          Icon(icon, size: tiny ? 12 : 14, color: accent),
          const SizedBox(width: 5),
          Expanded(
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(text: block.title, style: titleStyle),
                  if (fixed) fixedLabel,
                  TextSpan(text: '  ${hm(block.start)}', style: subStyle),
                ],
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (fixed) Icon(Icons.lock_rounded, size: 12, color: neo.fixed),
        ],
      );
    } else {
      content = Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          IconBadge(icon: icon, color: accent, size: 28),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  block.title,
                  style: titleStyle,
                  maxLines: height > 70 ? 2 : 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Text.rich(
                  TextSpan(
                    children: [
                      if (fixed) fixedLabel,
                      TextSpan(
                        text: formatRange(block.start, block.end),
                        style: subStyle,
                      ),
                    ],
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          if (fixed) Icon(Icons.lock_rounded, size: 13, color: neo.fixed),
        ],
      );
    }

    return Opacity(
      opacity: done ? 0.5 : 1,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        height: height,
        decoration: BoxDecoration(
          color: fixed ? neo.fixedFill : neo.tint(accent),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: fixed ? neo.fixed : accent.withValues(alpha: 0.18),
            width: fixed ? 1.5 : 1,
          ),
          boxShadow: [
            if (lifted)
              BoxShadow(
                color: neo.shadow.withValues(alpha: 0.3),
                blurRadius: 16,
                offset: const Offset(0, 6),
              )
            else if (isCurrent)
              BoxShadow(color: accent.withValues(alpha: 0.3), blurRadius: 10),
          ],
        ),
        padding: EdgeInsets.fromLTRB(
          8,
          tiny ? 0 : (compact ? 2 : 7),
          8,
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
