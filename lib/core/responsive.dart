import 'package:material_ui/material_ui.dart';

/// 画面の幅に合わせた見せ方。
///
/// - スマホ（幅 [wideBreakpoint] 未満）：下にタブ、画面いっぱいに表示。
/// - タブレット・PC（それ以上）：左にタブを縦に並べ、画面ごとに読みやすい幅で表示。
abstract final class Responsive {
  /// これ以上の幅を「広い画面」とする。
  static const wideBreakpoint = 720.0;

  /// 一覧や設定など、文字が中心の画面の幅。
  static const readableWidth = 760.0;

  /// 開いた画面（予定の編集・アドオンの画面など）の幅。
  static const pageWidth = 720.0;

  static bool isWide(BuildContext context) =>
      MediaQuery.sizeOf(context).width >= wideBreakpoint;
}

/// 広い画面で、中身を [maxWidth] までの幅にして中央に置く。
///
/// 中の画面がスマホの幅を前提に計算できるよう、MediaQuery の幅も合わせる。
class ReadableWidth extends StatelessWidget {
  const ReadableWidth({
    super.key,
    required this.child,
    this.maxWidth = Responsive.readableWidth,
  });

  final Widget child;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    // 幅をまたいでも中の画面の状態が消えないよう、いつも同じ形で組む
    return LayoutBuilder(
      builder: (context, c) {
        final media = MediaQuery.of(context);
        final width = c.maxWidth < maxWidth ? c.maxWidth : maxWidth;
        return ColoredBox(
          color: Theme.of(context).scaffoldBackgroundColor,
          child: Center(
            child: SizedBox(
              width: width,
              child: MediaQuery(
                data: c.maxWidth <= maxWidth
                    ? media
                    : media.copyWith(size: Size(width, media.size.height)),
                child: child,
              ),
            ),
          ),
        );
      },
    );
  }
}

/// 開いた画面（2枚目以降の画面）を、広い画面では中央のパネルにする。
///
/// 画面の切り替えの動きは、端末の標準のまま。
class PanelPageTransitionsBuilder extends PageTransitionsBuilder {
  const PanelPageTransitionsBuilder();

  static const _platformDefault = PageTransitionsTheme();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final page = route.isFirst ? child : _Panel(child: child);
    return _platformDefault.buildTransitions(
      route,
      context,
      animation,
      secondaryAnimation,
      page,
    );
  }
}

class _Panel extends StatelessWidget {
  const _Panel({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    const width = Responsive.pageWidth;
    if (media.size.width < Responsive.wideBreakpoint ||
        media.size.width <= width + 40) {
      return child;
    }
    final theme = Theme.of(context);
    return ColoredBox(
      color: Color.lerp(
        theme.scaffoldBackgroundColor,
        const Color(0xFF000000),
        0.04,
      )!,
      child: Center(
        child: Container(
          width: width,
          decoration: BoxDecoration(
            border: Border.symmetric(
              vertical: BorderSide(color: theme.dividerColor),
            ),
          ),
          child: MediaQuery(
            data: media.copyWith(size: Size(width, media.size.height)),
            child: ClipRect(child: child),
          ),
        ),
      ),
    );
  }
}

/// テーマに入れる、すべての端末で [PanelPageTransitionsBuilder] を使う設定。
const panelPageTransitionsTheme = PageTransitionsTheme(
  builders: {
    TargetPlatform.android: PanelPageTransitionsBuilder(),
    TargetPlatform.iOS: PanelPageTransitionsBuilder(),
    TargetPlatform.macOS: PanelPageTransitionsBuilder(),
    TargetPlatform.windows: PanelPageTransitionsBuilder(),
    TargetPlatform.linux: PanelPageTransitionsBuilder(),
    TargetPlatform.fuchsia: PanelPageTransitionsBuilder(),
  },
);
