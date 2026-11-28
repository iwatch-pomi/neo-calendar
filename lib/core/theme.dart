import 'package:material_ui/material_ui.dart';

/// NeoCalendar独自の色トークン。
///
/// - ずらせない予定（fixed）＝ 赤枠＋鍵。動かない「岩」のイメージ。
/// - ずらせる予定（flex）＝ 柔らかい塗り。流れる「水」のイメージ。
@immutable
class NeoColors extends ThemeExtension<NeoColors> {
  const NeoColors({
    required this.fixed,
    required this.fixedFill,
    required this.nowLine,
    required this.grid,
    required this.timelineBg,
    required this.flexPalette,
    required this.ink,
    required this.subtle,
  });

  final Color fixed;
  final Color fixedFill;
  final Color nowLine;
  final Color grid;
  final Color timelineBg;
  final List<Color> flexPalette;
  final Color ink;
  final Color subtle;

  static const light = NeoColors(
    fixed: Color(0xFFE5484D),
    fixedFill: Color(0xFFFFF0F0),
    nowLine: Color(0xFFE5484D),
    grid: Color(0xFFE8E4DE),
    timelineBg: Color(0xFFFAF8F5),
    flexPalette: [
      Color(0xFF6E6AE8), // indigo
      Color(0xFF12A594), // teal
      Color(0xFFF5A524), // amber
      Color(0xFF0090FF), // sky
      Color(0xFF8E4EC6), // violet
      Color(0xFFE93D82), // pink
    ],
    ink: Color(0xFF1F1D1A),
    subtle: Color(0xFF7A746B),
  );

  static const dark = NeoColors(
    fixed: Color(0xFFFF6369),
    fixedFill: Color(0xFF3B1719),
    nowLine: Color(0xFFFF6369),
    grid: Color(0xFF2A2A2F),
    timelineBg: Color(0xFF141416),
    flexPalette: [
      Color(0xFF8B87FF),
      Color(0xFF2EC8B4),
      Color(0xFFFFC14D),
      Color(0xFF4CB2FF),
      Color(0xFFB57BE8),
      Color(0xFFFF6FA6),
    ],
    ink: Color(0xFFF2EFEA),
    subtle: Color(0xFFA39D94),
  );

  Color flexColor(int? value) =>
      value != null ? Color(value) : flexPalette.first;

  @override
  NeoColors copyWith() => this;

  @override
  NeoColors lerp(NeoColors? other, double t) =>
      t < 0.5 ? this : (other ?? this);
}

extension NeoThemeX on BuildContext {
  NeoColors get neo => Theme.of(this).extension<NeoColors>()!;
}

ThemeData buildTheme(Brightness brightness) {
  final neo = brightness == Brightness.light ? NeoColors.light : NeoColors.dark;
  final scheme = ColorScheme.fromSeed(
    seedColor: const Color(0xFF6E6AE8),
    brightness: brightness,
    surface: neo.timelineBg,
  );
  return ThemeData(
    colorScheme: scheme,
    scaffoldBackgroundColor: neo.timelineBg,
    extensions: [neo],
    appBarTheme: AppBarTheme(
      backgroundColor: neo.timelineBg,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      titleTextStyle: TextStyle(
        color: neo.ink,
        fontSize: 20,
        fontWeight: FontWeight.w700,
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: scheme.surfaceContainer,
      indicatorColor: scheme.primaryContainer,
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      color: scheme.surfaceContainerLowest,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: neo.grid),
      ),
    ),
    inputDecorationTheme: const InputDecorationTheme(
      border: OutlineInputBorder(),
    ),
  );
}
