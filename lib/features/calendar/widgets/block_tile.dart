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
/// - fixed: 薄めの赤の塗り＋「（固定）」と鍵（ずらせない）
/// - flex : 薄めの水色の塗り（ずらせる）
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
    final accent = neo.eventAccent(block);
    final done = block.isDone;
    final compact = height < 46;
    final tiny = height < 24;
    final icon = blockIcon(block, addonIcon: addonIcon);

    final titleStyle = TextStyle(
      fontSize: tiny ? 10.5 : (compact ? 12 : 13.5),
      fontWeight: FontWeight.w600,
      height: 1.2,
      color: done ? neo.subtle : neo.ink,
    );
    final subStyle = TextStyle(
      fontSize: tiny ? 10 : 11,
      color: neo.subtle,
      height: 1.2,
    );
    final fixedLabel = TextSpan(
      text: '（固定）',
      style: subStyle.copyWith(color: neo.ink, fontWeight: FontWeight.w600),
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
          IconBadge(icon: icon, color: accent, size: 22),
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
      opacity: neo.eventOpacity(block),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        height: height,
        decoration: BoxDecoration(
          // 固定＝白＋薄い枠、ずらせる＝薄いグリーン、完了＝薄い水色。
          // 進行中・ドラッグ中は緑の線で囲む
          color: neo.eventFill(block),
          borderRadius: BorderRadius.circular(neo.r(10)),
          border: Border.all(
            color: lifted || isCurrent ? neo.primary : neo.eventBorder(block),
            width: lifted ? 1.5 : 1,
          ),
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
