import 'package:material_ui/material_ui.dart';

/// NeoCalendar独自の色トークン。
///
/// 余白と文字で見せるシンプルなデザイン：
/// - ごく薄いグレーの背景に白いカード。部品は薄い線で区切る（影は使わない）
/// - 選択中は黒いピル、補足は小さなグレーの文字
/// - 色が付くのは予定だけ：
///   - ずらせない予定（fixed）＝ 薄めの赤
///   - ずらせる予定（flex）　＝ 薄めの水色
@immutable
class NeoColors extends ThemeExtension<NeoColors> {
  const NeoColors({
    required this.primary,
    required this.primarySoft,
    required this.fixed,
    required this.fixedFill,
    required this.flex,
    required this.flexFill,
    required this.nowLine,
    required this.line,
    required this.grid,
    required this.timelineBg,
    required this.card,
    required this.ink,
    required this.subtle,
  });

  /// 強調色（黒）。選択中・主要ボタンなど。
  final Color primary;

  /// 選択中の背景などに使うごく薄いグレー。
  final Color primarySoft;

  /// ずらせない予定のアイコン・文字の色。
  final Color fixed;

  /// ずらせない予定の塗り（薄めの赤）。
  final Color fixedFill;

  /// ずらせる予定のアイコン・文字の色。
  final Color flex;

  /// ずらせる予定の塗り（薄めの水色）。
  final Color flexFill;
  final Color nowLine;

  /// 部品の輪郭線（薄いグレーの細い線）。
  final Color line;

  /// 時刻の罫線・区切り線（さらに薄い線）。
  final Color grid;

  /// 画面の背景（ごく薄いグレー）。
  final Color timelineBg;

  /// カードの背景（白）。
  final Color card;
  final Color ink;
  final Color subtle;

  static const light = NeoColors(
    primary: Color(0xFF1D1D1F),
    primarySoft: Color(0xFFEDEDEA),
    fixed: Color(0xFF1D1D1F),
    fixedFill: Color(0xFFFBE3E1),
    flex: Color(0xFF1D1D1F),
    flexFill: Color(0xFFDFEEFB),
    nowLine: Color(0xFF1D1D1F),
    line: Color(0xFFE6E5E0),
    grid: Color(0xFFEAE9E4),
    timelineBg: Color(0xFFF6F6F3),
    card: Color(0xFFFFFFFF),
    ink: Color(0xFF1D1D1F),
    subtle: Color(0xFF8A8A8E),
  );

  /// 予定のアイコン・文字の色。
  Color blockColor(bool fixed) => fixed ? this.fixed : flex;

  /// 予定の塗り（ずらせない＝薄めの赤、ずらせる＝薄めの水色）。
  Color blockFill(bool fixed) => fixed ? fixedFill : flexFill;

  /// 月表示の小さな点など、塗りでは見えにくい場所に使う少し濃い赤・水色。
  Color blockMark(bool fixed) =>
      fixed ? const Color(0xFFF28B82) : const Color(0xFF8AB4F8);

  /// 薄いグレーの細い枠。
  Border get outline => Border.all(color: line);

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
    // 予定以外はモノクロ（白・黒・グレー）に揃える
    primary: neo.primary,
    onPrimary: Colors.white,
    primaryContainer: neo.primarySoft,
    onPrimaryContainer: neo.ink,
    secondary: neo.primary,
    onSecondary: Colors.white,
    secondaryContainer: neo.primarySoft,
    onSecondaryContainer: neo.ink,
    tertiary: neo.primary,
    onTertiary: Colors.white,
    tertiaryContainer: neo.primarySoft,
    onTertiaryContainer: neo.ink,
    inversePrimary: neo.primarySoft,
    surfaceTint: Colors.transparent,
    surface: neo.timelineBg,
    onSurface: neo.ink,
    onSurfaceVariant: neo.subtle,
    surfaceContainerLowest: neo.card,
    surfaceContainerLow: neo.card,
    surfaceContainer: neo.card,
    surfaceContainerHigh: neo.card,
    surfaceContainerHighest: neo.primarySoft,
    outline: neo.line,
    outlineVariant: neo.grid,
    error: neo.ink,
  );
  final shape = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(14),
    side: BorderSide(color: neo.line),
  );
  final buttonShape = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(20),
  );

  return ThemeData(
    colorScheme: scheme,
    scaffoldBackgroundColor: neo.timelineBg,
    canvasColor: neo.timelineBg,
    extensions: const [neo],
    dividerColor: neo.grid,
    dividerTheme: DividerThemeData(color: neo.grid, thickness: 1, space: 1),
    appBarTheme: AppBarTheme(
      backgroundColor: neo.timelineBg,
      surfaceTintColor: Colors.transparent,
      foregroundColor: neo.ink,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: true,
      titleTextStyle: TextStyle(
        color: neo.ink,
        fontSize: 16,
        fontWeight: FontWeight.w700,
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: neo.timelineBg,
      surfaceTintColor: Colors.transparent,
      indicatorColor: Colors.transparent,
      elevation: 0,
      height: 60,
      iconTheme: WidgetStateProperty.resolveWith(
        (s) => IconThemeData(
          color: s.contains(WidgetState.selected) ? neo.ink : neo.subtle,
          size: 22,
        ),
      ),
      labelTextStyle: WidgetStateProperty.resolveWith(
        (s) => TextStyle(
          fontSize: 11,
          fontWeight: s.contains(WidgetState.selected)
              ? FontWeight.w700
              : FontWeight.w500,
          color: s.contains(WidgetState.selected) ? neo.ink : neo.subtle,
        ),
      ),
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      color: neo.card,
      surfaceTintColor: Colors.transparent,
      shape: shape,
    ),
    floatingActionButtonTheme: const FloatingActionButtonThemeData(
      backgroundColor: Color(0xFF202124),
      foregroundColor: Colors.white,
      // 通常のFABは丸、文字付きのFABは角丸の横長になる
      shape: StadiumBorder(),
      elevation: 0,
      highlightElevation: 0,
      focusElevation: 0,
      hoverElevation: 0,
      extendedTextStyle: TextStyle(fontWeight: FontWeight.w600),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: neo.primary,
        foregroundColor: Colors.white,
        shape: buttonShape,
        textStyle: const TextStyle(fontWeight: FontWeight.w600),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: neo.ink,
        side: BorderSide(color: neo.line),
        shape: buttonShape,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(foregroundColor: neo.ink),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(foregroundColor: neo.ink),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: neo.card,
      selectedColor: neo.primary,
      side: BorderSide(color: neo.line),
      labelStyle: TextStyle(color: neo.ink, fontWeight: FontWeight.w500),
      secondaryLabelStyle: const TextStyle(
        color: Colors.white,
        fontWeight: FontWeight.w600,
      ),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      showCheckmark: false,
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        side: WidgetStateProperty.all(BorderSide(color: neo.line)),
        shape: WidgetStateProperty.all(buttonShape),
        backgroundColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? neo.primary : neo.card,
        ),
        foregroundColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? Colors.white : neo.ink,
        ),
        textStyle: WidgetStateProperty.all(
          const TextStyle(fontWeight: FontWeight.w600),
        ),
      ),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? Colors.white : neo.ink,
      ),
      trackColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? neo.primary : neo.card,
      ),
      trackOutlineColor: WidgetStateProperty.all(neo.line),
    ),
    checkboxTheme: CheckboxThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(3)),
      side: BorderSide(color: neo.subtle, width: 1.5),
      fillColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? neo.primary : null,
      ),
    ),
    badgeTheme: BadgeThemeData(
      backgroundColor: neo.primary,
      textColor: Colors.white,
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: neo.primary,
      linearTrackColor: neo.primarySoft,
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: neo.ink,
      contentTextStyle: const TextStyle(color: Colors.white, fontSize: 14),
      actionTextColor: Colors.white,
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: neo.card,
      surfaceTintColor: Colors.transparent,
      showDragHandle: true,
      dragHandleColor: neo.grid,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
        side: BorderSide(color: neo.line),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: neo.card,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: shape,
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: neo.card,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: shape,
    ),
    datePickerTheme: DatePickerThemeData(
      backgroundColor: neo.card,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: shape,
    ),
    timePickerTheme: TimePickerThemeData(
      backgroundColor: neo.card,
      elevation: 0,
      shape: shape,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: neo.card,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: neo.line),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: neo.line),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: neo.ink, width: 1.5),
      ),
    ),
  );
}
