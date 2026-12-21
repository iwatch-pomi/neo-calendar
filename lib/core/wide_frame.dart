import 'package:material_ui/material_ui.dart';

/// PC のブラウザなど、横に広い画面では、アプリを中央に程よい幅で表示する。
/// （画面はスマホの幅で作っているため、横いっぱいに広げると読みにくい）
class WideFrame extends StatelessWidget {
  const WideFrame({super.key, required this.child});

  final Widget? child;

  /// これより広い画面で、中央に寄せる。
  static const maxWidth = 600.0;

  @override
  Widget build(BuildContext context) {
    final child = this.child ?? const SizedBox.shrink();
    final media = MediaQuery.of(context);
    if (media.size.width <= maxWidth + 40) return child;
    return ColoredBox(
      color: const Color(0xFFEEF2F0),
      child: Center(
        child: Container(
          width: maxWidth,
          decoration: const BoxDecoration(
            border: Border.symmetric(
              vertical: BorderSide(color: Color(0xFFDDE3E0)),
            ),
          ),
          child: MediaQuery(
            data: media.copyWith(size: Size(maxWidth, media.size.height)),
            child: ClipRect(child: child),
          ),
        ),
      ),
    );
  }
}
