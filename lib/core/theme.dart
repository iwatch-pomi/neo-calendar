import 'package:material_ui/material_ui.dart';

import '../data/models.dart';
import 'event_tint.dart';
import 'responsive.dart';

/// ラボカレ独自の色トークン。
///
/// 白をメインに、余白と文字のメリハリで見せるデザイン：
/// - 背景は純白、アクセントは落ち着いたグリーン、文字はチャコール
/// - 部品は薄いグレーの線で区切る（影は使わない）
/// - 予定：固定＝白＋薄いグレーの枠、ずらせる予定＝ごく薄いグリーン、完了＝ごく薄い水色
@immutable
class NeoColors extends ThemeExtension<NeoColors> {
  const NeoColors({
    required this.primary,
    required this.primarySoft,
    required this.fixed,
    required this.fixedFill,
    required this.fixedBorder,
    required this.flex,
    required this.flexFill,
    required this.doneFill,
    required this.nowLine,
    required this.line,
    required this.grid,
    required this.timelineBg,
    required this.card,
    required this.ink,
    required this.subtle,
    this.cornerScale = 1,
    this.outlineEvents = false,
  });

  /// メインカラーと背景から、ほかの色を組み立てる（アドオン「着せかえ」）。
  /// 背景は白に近い色だけを想定している（文字はチャコールのまま）。
  factory NeoColors.from({
    required Color primary,
    Color background = const Color(0xFFFFFFFF),
    double cornerScale = 1,
    bool outlineEvents = false,
  }) {
    Color mix(double amount) => Color.lerp(background, primary, amount)!;
    return NeoColors(
      primary: primary,
      primarySoft: mix(0.10),
      fixed: light.fixed,
      fixedFill: background,
      fixedBorder: light.fixedBorder,
      flex: primary,
      flexFill: mix(0.09),
      doneFill: Color.lerp(background, const Color(0xFF8AB4E8), 0.14)!,
      nowLine: primary,
      line: light.line,
      grid: light.grid,
      timelineBg: background,
      card: background,
      ink: light.ink,
      subtle: light.subtle,
      cornerScale: cornerScale,
      outlineEvents: outlineEvents,
    );
  }

  /// メインカラー（落ち着いたグリーン）。選択中・主要ボタンなど。
  final Color primary;

  /// ごく薄いグリーン（ピルの背景など）。
  final Color primarySoft;

  /// ずらせない予定のアイコン・補足の色（グレー）。
  final Color fixed;

  /// ずらせない予定の塗り（白）。
  final Color fixedFill;

  /// ずらせない予定の枠（薄いグレー）。
  final Color fixedBorder;

  /// ずらせる予定のアイコンの色（グリーン）。
  final Color flex;

  /// ずらせる予定の塗り（ごく薄いグリーン）。
  final Color flexFill;

  /// 完了した予定の塗り（ごく薄い水色）。
  final Color doneFill;
  final Color nowLine;

  /// 部品の輪郭線（薄いグレーの細い線）。
  final Color line;

  /// 時刻の罫線・区切り線（さらに薄い線）。
  final Color grid;

  /// 画面の背景（純白）。
  final Color timelineBg;

  /// カードの背景（白）。
  final Color card;
  final Color ink;
  final Color subtle;

  /// 角の丸みの倍率（着せかえの「デザイン」。1 がふつう）。
  final double cornerScale;

  /// ずらせる予定を塗りではなく枠線で見せる（着せかえの「デザイン」）。
  final bool outlineEvents;

  /// 角の丸み（[cornerScale] を掛けたもの）。
  double r(double radius) => radius * cornerScale;

  static const light = NeoColors(
    primary: Color(0xFF18A783),
    primarySoft: Color(0xFFE8F6F1),
    fixed: Color(0xFF80868B),
    fixedFill: Color(0xFFFFFFFF),
    fixedBorder: Color(0xFFE3E5E8),
    flex: Color(0xFF18A783),
    flexFill: Color(0xFFEAF6F1),
    doneFill: Color(0xFFEEF4FB),
    nowLine: Color(0xFF18A783),
    line: Color(0xFFE3E5E8),
    grid: Color(0xFFF1F3F4),
    timelineBg: Color(0xFFFFFFFF),
    card: Color(0xFFFFFFFF),
    ink: Color(0xFF202124),
    subtle: Color(0xFF80868B),
  );

  /// 予定の種類ごとのアイコンの色。
  Color blockColor(bool fixed) => fixed ? this.fixed : flex;

  /// 予定の種類ごとの塗り（固定＝白、ずらせる＝ごく薄いグリーン。枠線のデザインなら白）。
  Color blockFill(bool fixed) => fixed || outlineEvents ? fixedFill : flexFill;

  /// 予定1件の塗り（完了なら水色。色の指定があればその色を混ぜる）。
  Color eventFill(Block b) {
    if (b.isDone) return doneFill;
    final tint = BlockTint.decode(b.colorValue);
    final base = tint?.tint.color;
    if (tint == null) return blockFill(b.isFixed);
    if (base == null) {
      // いつもの色：濃いめのときだけ少し濃くする（薄めは [eventOpacity] で薄く見せる）
      if (tint.strength != TintStrength.strong) return blockFill(b.isFixed);
      return b.isFixed
          ? Color.lerp(timelineBg, fixed, 0.10)!
          : Color.lerp(timelineBg, primary, 0.20)!;
    }
    if (outlineEvents && !b.isFixed) return fixedFill;
    return Color.lerp(timelineBg, base, tint.strength.fill)!;
  }

  /// 予定1件の枠（固定だけ薄いグレーの枠、ほかは塗りだけ。枠線のデザインなら、ずらせる予定はメインカラーの枠）。
  /// 色の指定があれば、枠もその色にする。
  Color eventBorder(Block b) {
    if (b.isDone) return Colors.transparent;
    final base = BlockTint.decode(b.colorValue)?.tint.color;
    if (base != null) {
      if (b.isFixed) return base.withValues(alpha: 0.45);
      return outlineEvents ? base.withValues(alpha: 0.6) : Colors.transparent;
    }
    if (b.isFixed) return fixedBorder;
    return outlineEvents ? primary.withValues(alpha: 0.6) : Colors.transparent;
  }

  /// 予定1件のアイコンの色（色の指定があればその色）。
  Color eventAccent(Block b) =>
      BlockTint.decode(b.colorValue)?.tint.color ?? blockColor(b.isFixed);

  /// 予定1件の不透明度（完了と「いつもの色・薄め」は薄く見せる）。
  double eventOpacity(Block b, {double done = 0.75}) {
    if (b.isDone) return done;
    final tint = BlockTint.decode(b.colorValue);
    return tint != null &&
            tint.tint == EventTint.standard &&
            tint.strength == TintStrength.light
        ? 0.6
        : 1;
  }

  /// 月表示の小さな点（固定＝グレー、ずらせる＝グリーン）。
  Color blockMark(bool fixed) => fixed ? const Color(0xFFBDC1C6) : primary;

  /// 薄いグレーの細い枠。
  Border get outline => Border.all(color: line);

  @override
  NeoColors copyWith() => this;

  @override
  bool operator ==(Object other) =>
      other is NeoColors &&
      other.primary == primary &&
      other.timelineBg == timelineBg &&
      other.cornerScale == cornerScale &&
      other.outlineEvents == outlineEvents;

  @override
  int get hashCode =>
      Object.hash(primary, timelineBg, cornerScale, outlineEvents);

  @override
  NeoColors lerp(NeoColors? other, double t) =>
      t < 0.5 ? this : (other ?? this);
}

extension NeoThemeX on BuildContext {
  NeoColors get neo => Theme.of(this).extension<NeoColors>()!;
}

ThemeData buildTheme([NeoColors neo = NeoColors.light]) {
  final scheme = ColorScheme.fromSeed(seedColor: neo.primary).copyWith(
    // 副次色もメインのグリーンに揃える
    primary: neo.primary,
    onPrimary: Colors.white,
    primaryContainer: neo.primarySoft,
    onPrimaryContainer: neo.primary,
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
    surfaceContainerHighest: neo.grid,
    outline: neo.line,
    outlineVariant: neo.grid,
    error: neo.ink,
  );
  final shape = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(neo.r(14)),
    side: BorderSide(color: neo.line),
  );
  final buttonShape = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(neo.r(20)),
  );

  return ThemeData(
    colorScheme: scheme,
    scaffoldBackgroundColor: neo.timelineBg,
    canvasColor: neo.timelineBg,
    extensions: [neo],
    // タブレット・PC では、開いた画面を中央のパネルにする
    pageTransitionsTheme: panelPageTransitionsTheme,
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
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: neo.primary,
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
      style: TextButton.styleFrom(foregroundColor: neo.primary),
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
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(neo.r(20)),
      ),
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
      thumbColor: WidgetStateProperty.all(Colors.white),
      trackColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? neo.primary : neo.grid,
      ),
      trackOutlineColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? neo.primary : neo.line,
      ),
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
      actionTextColor: Color.lerp(neo.primary, Colors.white, 0.45),
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(neo.r(14)),
      ),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: neo.card,
      surfaceTintColor: Colors.transparent,
      showDragHandle: true,
      dragHandleColor: neo.grid,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(neo.r(20))),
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
        borderRadius: BorderRadius.circular(neo.r(12)),
        borderSide: BorderSide(color: neo.line),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(neo.r(12)),
        borderSide: BorderSide(color: neo.line),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(neo.r(12)),
        borderSide: BorderSide(color: neo.primary, width: 1.5),
      ),
    ),
  );
}
