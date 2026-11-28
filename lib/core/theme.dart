import 'package:material_ui/material_ui.dart';

/// NeoCalendar独自の色トークン。
///
/// 白〜淡い水色を基調に、青をアクセントにした明るいデザイン。
/// 予定の色は2色だけ：
/// - ずらせない予定（fixed）＝ 赤（淡い赤の塗り＋細い赤枠）
/// - ずらせる予定（flex）　＝ 水色
@immutable
class NeoColors extends ThemeExtension<NeoColors> {
  const NeoColors({
    required this.primary,
    required this.primarySoft,
    required this.fixed,
    required this.fixedFill,
    required this.flex,
    required this.nowLine,
    required this.grid,
    required this.timelineBg,
    required this.card,
    required this.shadow,
    required this.ink,
    required this.subtle,
  });

  /// アクセントの青。
  final Color primary;

  /// 淡い青（ピル・選択中の背景など）。
  final Color primarySoft;

  /// ずらせない予定の赤。
  final Color fixed;
  final Color fixedFill;

  /// ずらせる予定の水色。
  final Color flex;
  final Color nowLine;

  /// 罫線・境界線。
  final Color grid;

  /// 画面の背景（ごく淡い水色）。
  final Color timelineBg;

  /// カードの背景。
  final Color card;
  final Color shadow;
  final Color ink;
  final Color subtle;

  static const light = NeoColors(
    primary: Color(0xFF2F8CF0),
    primarySoft: Color(0xFFE6F1FF),
    fixed: Color(0xFFEF5350),
    fixedFill: Color(0xFFFFEFEF),
    flex: Color(0xFF2F8CF0),
    nowLine: Color(0xFF2F8CF0),
    grid: Color(0xFFE3ECF7),
    timelineBg: Color(0xFFF4F8FE),
    card: Color(0xFFFFFFFF),
    shadow: Color(0x142F80ED),
    ink: Color(0xFF1E2A3B),
    subtle: Color(0xFF7A879A),
  );

  /// 予定の色（ずらせない＝赤、ずらせる＝水色）。
  Color blockColor(bool fixed) => fixed ? this.fixed : flex;

  /// 予定の塗り色（アクセント色を背景に薄く混ぜる）。
  Color tint(Color accent) =>
      Color.alphaBlend(accent.withValues(alpha: 0.12), card);

  /// カードの柔らかい影。
  List<BoxShadow> get softShadow => [
    BoxShadow(color: shadow, blurRadius: 16, offset: const Offset(0, 4)),
  ];

  @override
  NeoColors copyWith() => this;

  @override
  NeoColors lerp(NeoColors? other, double t) =>
      t < 0.5 ? this : (other ?? this);
}

extension NeoThemeX on BuildContext {
  NeoColors get neo => Theme.of(this).extension<NeoColors>()!;
}

ThemeData buildTheme() {
  const neo = NeoColors.light;
  final scheme = ColorScheme.fromSeed(seedColor: neo.primary).copyWith(
    primary: neo.primary,
    onPrimary: Colors.white,
    primaryContainer: neo.primarySoft,
    onPrimaryContainer: neo.primary,
    // 紫系の色が出ないよう、副次色もすべて青に揃える
    secondary: neo.primary,
    onSecondary: Colors.white,
    secondaryContainer: neo.primarySoft,
    onSecondaryContainer: neo.primary,
    tertiary: neo.primary,
    onTertiary: Colors.white,
    tertiaryContainer: neo.primarySoft,
    onTertiaryContainer: neo.primary,
    inversePrimary: neo.primarySoft,
    surfaceTint: Colors.transparent,
    surface: neo.timelineBg,
    onSurface: neo.ink,
    onSurfaceVariant: neo.subtle,
    surfaceContainerLowest: neo.card,
    surfaceContainerLow: neo.card,
    surfaceContainer: neo.card,
    surfaceContainerHigh: neo.card,
    outlineVariant: neo.grid,
    error: neo.fixed,
  );
  final pill = RoundedRectangleBorder(borderRadius: BorderRadius.circular(14));

  return ThemeData(
    colorScheme: scheme,
    scaffoldBackgroundColor: neo.timelineBg,
    extensions: const [neo],
    dividerColor: neo.grid,
    appBarTheme: AppBarTheme(
      backgroundColor: neo.timelineBg,
      surfaceTintColor: Colors.transparent,
      foregroundColor: neo.ink,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: true,
      titleTextStyle: TextStyle(
        color: neo.ink,
        fontSize: 18,
        fontWeight: FontWeight.w700,
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: neo.card,
      surfaceTintColor: Colors.transparent,
      indicatorColor: neo.primarySoft,
      elevation: 0,
      height: 64,
      iconTheme: WidgetStateProperty.resolveWith(
        (s) => IconThemeData(
          color: s.contains(WidgetState.selected) ? neo.primary : neo.subtle,
          size: 24,
        ),
      ),
      labelTextStyle: WidgetStateProperty.resolveWith(
        (s) => TextStyle(
          fontSize: 11,
          fontWeight: s.contains(WidgetState.selected)
              ? FontWeight.w700
              : FontWeight.w500,
          color: s.contains(WidgetState.selected) ? neo.primary : neo.subtle,
        ),
      ),
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      color: neo.card,
      surfaceTintColor: Colors.transparent,
      shadowColor: neo.shadow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: neo.grid),
      ),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: neo.primary,
      foregroundColor: Colors.white,
      // 通常のFABは丸、文字付きのFABは角丸の横長になる
      shape: const StadiumBorder(),
      elevation: 4,
      extendedTextStyle: const TextStyle(fontWeight: FontWeight.w700),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: neo.primary,
        foregroundColor: Colors.white,
        shape: pill,
        textStyle: const TextStyle(fontWeight: FontWeight.w700),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: neo.primary,
        side: BorderSide(color: neo.grid),
        shape: pill,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(foregroundColor: neo.primary),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: neo.card,
      selectedColor: neo.primary,
      side: BorderSide(color: neo.grid),
      labelStyle: TextStyle(color: neo.ink, fontWeight: FontWeight.w600),
      secondaryLabelStyle: const TextStyle(
        color: Colors.white,
        fontWeight: FontWeight.w700,
      ),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      showCheckmark: false,
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        side: WidgetStateProperty.all(BorderSide(color: neo.grid)),
        backgroundColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? neo.primary : neo.card,
        ),
        foregroundColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? Colors.white : neo.ink,
        ),
        textStyle: WidgetStateProperty.all(
          const TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.all(Colors.white),
      trackColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? neo.primary : neo.grid,
      ),
      trackOutlineColor: WidgetStateProperty.all(Colors.transparent),
    ),
    checkboxTheme: CheckboxThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(5)),
      side: BorderSide(color: neo.subtle.withValues(alpha: 0.6), width: 1.5),
      fillColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? neo.primary : null,
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: neo.card,
      contentTextStyle: TextStyle(color: neo.ink, fontSize: 14),
      actionTextColor: neo.primary,
      elevation: 6,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: neo.card,
      surfaceTintColor: Colors.transparent,
      showDragHandle: true,
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: neo.card,
      surfaceTintColor: Colors.transparent,
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: neo.card,
      surfaceTintColor: Colors.transparent,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: neo.card,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: neo.grid),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: neo.grid),
      ),
    ),
  );
}
