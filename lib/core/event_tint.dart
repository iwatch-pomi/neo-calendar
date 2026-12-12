import 'package:material_ui/material_ui.dart';

/// 予定の色（カレンダー上で、いつもの色の代わりに使う色）。
///
/// アドオン「ルーティン」が、ルーティンの予定に付ける。
enum EventTint {
  /// いつもの色（ずらせない予定＝白、ずらせる予定＝メインカラー）。
  standard('いつもの色', null),
  green('グリーン', Color(0xFF18A783)),
  blue('ブルー', Color(0xFF3D7DD8)),
  purple('パープル', Color(0xFF8B6BD6)),
  pink('ピンク', Color(0xFFE0679A)),
  orange('オレンジ', Color(0xFFE8863A)),
  yellow('イエロー', Color(0xFFD4A21C)),
  gray('グレー', Color(0xFF7A8590));

  const EventTint(this.label, this.color);
  final String label;

  /// 色。いつもの色なら null。
  final Color? color;

  static EventTint byName(Object? name) =>
      values.where((v) => v.name == name).firstOrNull ?? standard;
}

/// 色の濃さ。
enum TintStrength {
  light('薄め', 0.08),
  normal('ふつう', 0.16),
  strong('濃いめ', 0.28);

  const TintStrength(this.label, this.fill);
  final String label;

  /// 背景に色を混ぜる割合。
  final double fill;

  static TintStrength byName(Object? name) =>
      values.where((v) => v.name == name).firstOrNull ?? normal;
}

/// 予定の色と濃さ。予定（Block）の `colorValue` に1つの数で入れる。
///
/// 数の形：上位8ビット＝濃さ（1〜3）、下位24ビット＝色の RGB（0 ならいつもの色）。
@immutable
class BlockTint {
  const BlockTint(this.tint, this.strength);

  final EventTint tint;
  final TintStrength strength;

  /// 色を変えない（いつもの色・ふつう）ときは null。
  int? get value {
    if (tint == EventTint.standard && strength == TintStrength.normal) {
      return null;
    }
    final rgb = (tint.color?.toARGB32() ?? 0) & 0xFFFFFF;
    return ((strength.index + 1) << 24) | rgb;
  }

  /// `colorValue` から読む。null なら色の指定なし。
  static BlockTint? decode(int? value) {
    if (value == null) return null;
    final level = (value >> 24) & 0xFF;
    final strength = level >= 1 && level <= TintStrength.values.length
        ? TintStrength.values[level - 1]
        : TintStrength.normal;
    final rgb = value & 0xFFFFFF;
    final tint = rgb == 0
        ? EventTint.standard
        : EventTint.values.firstWhere(
            (t) => t.color != null && (t.color!.toARGB32() & 0xFFFFFF) == rgb,
            orElse: () => EventTint.gray,
          );
    return BlockTint(tint, strength);
  }

  @override
  bool operator ==(Object other) =>
      other is BlockTint && other.tint == tint && other.strength == strength;

  @override
  int get hashCode => Object.hash(tint, strength);
}
