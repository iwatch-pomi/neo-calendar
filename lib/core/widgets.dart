import 'package:material_ui/material_ui.dart';

import 'theme.dart';

/// 白いカード。薄い線の枠で、影は付けない。
class NeoCard extends StatelessWidget {
  const NeoCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.margin = const EdgeInsets.symmetric(vertical: 6),
    this.onTap,
    this.color,
    this.radius = 14,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry margin;
  final VoidCallback? onTap;
  final Color? color;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final neo = context.neo;
    final shape = BorderRadius.circular(neo.r(radius));
    return Padding(
      padding: margin,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: color ?? neo.card,
          borderRadius: shape,
          border: neo.outline,
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: shape,
            onTap: onTap,
            child: Padding(padding: padding, child: child),
          ),
        ),
      ),
    );
  }
}

/// 行頭のアイコン（予定・アドオン・設定）。飾りの背景は付けない。
class IconBadge extends StatelessWidget {
  const IconBadge({
    super.key,
    required this.icon,
    required this.color,
    this.size = 40,
  });

  final IconData icon;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: Icon(icon, color: color, size: size * 0.6),
    );
  }
}

/// 薄いグリーンの小さなボタン（「今日 14:00」「今日へ」など）。
class Pill extends StatelessWidget {
  const Pill({
    super.key,
    required this.label,
    this.icon,
    this.onTap,
    this.color,
  });

  final String label;
  final IconData? icon;
  final VoidCallback? onTap;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final neo = context.neo;
    final fg = color ?? neo.primary;
    const shape = StadiumBorder();
    return Material(
      color: color == null ? neo.primarySoft : fg.withValues(alpha: 0.1),
      shape: shape,
      child: InkWell(
        customBorder: shape,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 15, color: fg),
                const SizedBox(width: 4),
              ],
              Text(
                label,
                style: TextStyle(
                  color: fg,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 画面上部の見出し。小さな補足（日付など）＋大きなタイトル＋右側の操作。
class PageHeader extends StatelessWidget {
  const PageHeader({
    super.key,
    required this.title,
    this.overline,
    this.subtitle,
    this.actions = const [],
    this.titleTrailing,
    this.padding = const EdgeInsets.fromLTRB(20, 12, 8, 8),
    this.onOverlineTap,
  });

  /// 指定すると、上の小さな文字に「⌄」を付けてタップできるようにする。
  final VoidCallback? onOverlineTap;

  final String title;
  final EdgeInsetsGeometry padding;

  /// タイトルの上の小さな文字（日付など）。
  final String? overline;

  /// タイトルの下の小さな文字（件数など）。
  final String? subtitle;
  final List<Widget> actions;

  /// タイトルのすぐ右に置く小さな部品（「今日」など）。
  final Widget? titleTrailing;

  @override
  Widget build(BuildContext context) {
    final neo = context.neo;
    return Padding(
      padding: padding,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (overline != null)
                  GestureDetector(
                    onTap: onOverlineTap,
                    behavior: HitTestBehavior.opaque,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          overline!,
                          style: TextStyle(fontSize: 13, color: neo.subtle),
                        ),
                        if (onOverlineTap != null)
                          Icon(
                            Icons.keyboard_arrow_down_rounded,
                            size: 18,
                            color: neo.subtle,
                          ),
                      ],
                    ),
                  ),
                const SizedBox(height: 2),
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 26,
                          height: 1.2,
                          fontWeight: FontWeight.w700,
                          color: neo.ink,
                        ),
                      ),
                    ),
                    if (titleTrailing != null) ...[
                      const SizedBox(width: 8),
                      titleTrailing!,
                    ],
                  ],
                ),
                if (subtitle != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    subtitle!,
                    style: TextStyle(fontSize: 13, color: neo.subtle),
                  ),
                ],
              ],
            ),
          ),
          ...actions,
        ],
      ),
    );
  }
}

/// 小さなグレーの見出し＋件数（「未配置 5」など）。
class SectionLabel extends StatelessWidget {
  const SectionLabel(
    this.text, {
    super.key,
    this.count,
    this.trailing,
    this.padding = const EdgeInsets.fromLTRB(6, 18, 6, 6),
  });
  final String text;
  final EdgeInsetsGeometry padding;
  final int? count;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final neo = context.neo;
    return Padding(
      padding: padding,
      child: Row(
        children: [
          Text(
            text,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: neo.subtle,
            ),
          ),
          if (count != null) ...[
            const SizedBox(width: 6),
            Text('$count', style: TextStyle(fontSize: 12.5, color: neo.subtle)),
          ],
          const Spacer(),
          ?trailing,
        ],
      ),
    );
  }
}

/// 選択肢を横に並べ、選んだものだけ黒いピルにする切り替え。
class PillSelector<T> extends StatelessWidget {
  const PillSelector({
    super.key,
    required this.options,
    required this.selected,
    required this.onSelected,
    this.compact = false,
  });

  final List<(T, String)> options;
  final T selected;
  final ValueChanged<T> onSelected;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final neo = context.neo;
    return Wrap(
      spacing: 2,
      runSpacing: 4,
      children: [
        for (final (value, label) in options)
          Material(
            color: value == selected ? neo.primary : Colors.transparent,
            shape: const StadiumBorder(),
            child: InkWell(
              customBorder: const StadiumBorder(),
              onTap: () => onSelected(value),
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: compact ? 12 : 16,
                  vertical: compact ? 6 : 8,
                ),
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: compact ? 13 : 14,
                    fontWeight: value == selected
                        ? FontWeight.w600
                        : FontWeight.w500,
                    color: value == selected ? Colors.white : neo.subtle,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// 丸いチェック（タスクの完了）。
class RoundCheck extends StatelessWidget {
  const RoundCheck({super.key, required this.value, required this.onChanged});
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final neo = context.neo;
    return IconButton(
      tooltip: value ? '未完了に戻す' : '完了',
      onPressed: () => onChanged(!value),
      icon: Icon(
        value ? Icons.check_circle_rounded : Icons.radio_button_unchecked,
        color: value ? neo.primary : neo.subtle.withValues(alpha: 0.7),
        size: 24,
      ),
    );
  }
}

/// セクション見出し。
class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key, this.trailing});
  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final neo = context.neo;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 16, 4, 6),
      child: Row(
        children: [
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: neo.ink,
              ),
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}
