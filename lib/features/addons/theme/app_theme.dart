import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme.dart';
import '../../../data/providers.dart';
import '../addon_registry.dart';
import '../store/store_pack_service.dart';

/// アドオン「着せかえ」の ID。
const themeAddonId = 'theme';

/// 角の丸み。
enum CornerStyle {
  round('まるい', 1.45),
  normal('ふつう', 1),
  square('かっちり', 0.4);

  const CornerStyle(this.label, this.scale);
  final String label;
  final double scale;

  static CornerStyle? byName(Object? name) =>
      values.where((v) => v.name == name).firstOrNull;
}

/// ずらせる予定の見た目。
enum EventStyle {
  fill('塗り'),
  outline('枠線');

  const EventStyle(this.label);
  final String label;

  static EventStyle? byName(Object? name) =>
      values.where((v) => v.name == name).firstOrNull;
}

/// 着せかえ（色の組み合わせと、おすすめのデザイン）。
@immutable
class AppTheme {
  const AppTheme({
    required this.id,
    required this.name,
    required this.primary,
    this.background = const Color(0xFFFFFFFF),
    this.corner = CornerStyle.normal,
    this.events = EventStyle.fill,
  });

  final String id;
  final String name;
  final Color primary;
  final Color background;
  final CornerStyle corner;
  final EventStyle events;

  NeoColors colors({CornerStyle? corner, EventStyle? events}) => NeoColors.from(
    primary: primary,
    background: background,
    cornerScale: (corner ?? this.corner).scale,
    outlineEvents: (events ?? this.events) == EventStyle.outline,
  );

  /// 端末・Firestore に保存する形（ストアの JSON と同じ形）。
  Map<String, Object?> toMap() => {
    'name': name,
    'colors': {'primary': _hex(primary), 'background': _hex(background)},
    'design': {'corner': corner.name, 'events': events.name},
  };

  @override
  bool operator ==(Object other) =>
      other is AppTheme &&
      other.id == id &&
      other.name == name &&
      other.primary == primary &&
      other.background == background &&
      other.corner == corner &&
      other.events == events;

  @override
  int get hashCode =>
      Object.hash(id, name, primary, background, corner, events);
}

/// アプリに入っている着せかえ。
const builtInThemes = [
  AppTheme(id: 'mint', name: 'ミント', primary: Color(0xFF18A783)),
  AppTheme(
    id: 'mono',
    name: 'モノクロ',
    primary: Color(0xFF3C4043),
    corner: CornerStyle.square,
    events: EventStyle.outline,
  ),
];

const defaultThemeId = 'mint';

/// 着せかえを読めなかった・中身がおかしい。
class ThemeFormatException implements Exception {
  const ThemeFormatException(this.message);
  final String message;
  @override
  String toString() => message;
}

const maxThemeNameLength = 20;

/// 白い文字をのせても読めるか（ボタンの文字は白）。WCAG の大きい文字の基準 3:1。
bool readableWithWhite(Color c) => (1.05) / (c.computeLuminance() + 0.05) >= 3;

/// 背景が十分に明るいか（文字はチャコールのまま）。
bool lightEnoughBackground(Color c) => c.computeLuminance() >= 0.85;

Color? _parseHex(Object? v) {
  if (v is! String) return null;
  final m = RegExp(r'^#([0-9a-fA-F]{6})$').firstMatch(v.trim());
  if (m == null) return null;
  return Color(0xFF000000 | int.parse(m.group(1)!, radix: 16));
}

String _hex(Color c) =>
    '#${(c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';

/// ストアの JSON（`{name, colors: {primary, background}, design: {corner, events}}`）を着せかえにする。
AppTheme parseStoreTheme(Object? json, {required String id}) {
  const broken = ThemeFormatException('着せかえの中身を読めませんでした');
  if (json is! Map || !isValidStoreId(id)) throw broken;
  final name = json['name'];
  final colors = json['colors'];
  final design = json['design'] ?? const {};
  if (name is! String || colors is! Map || design is! Map) throw broken;
  final trimmed = name.trim();
  if (trimmed.isEmpty || trimmed.length > maxThemeNameLength) throw broken;

  final primary = _parseHex(colors['primary']);
  final background = colors['background'] == null
      ? const Color(0xFFFFFFFF)
      : _parseHex(colors['background']);
  if (primary == null || background == null) throw broken;
  if (!readableWithWhite(primary) || !lightEnoughBackground(background)) {
    throw broken;
  }
  final corner = design['corner'] == null
      ? CornerStyle.normal
      : CornerStyle.byName(design['corner']);
  final events = design['events'] == null
      ? EventStyle.fill
      : EventStyle.byName(design['events']);
  if (corner == null || events == null) throw broken;
  return AppTheme(
    id: id,
    name: trimmed,
    primary: primary,
    background: background,
    corner: corner,
    events: events,
  );
}

/// 着せかえの設定（アドオンの設定に保存。複数の端末で同じになる）。
@immutable
class ThemeSettings {
  const ThemeSettings({
    this.selected = defaultThemeId,
    this.installed = const [],
    this.corner,
    this.events,
  });

  /// 選んでいる着せかえの ID。
  final String selected;

  /// ストアから追加した着せかえ。
  final List<AppTheme> installed;

  /// デザインを自分で変えたとき（null なら着せかえのおすすめ）。
  final CornerStyle? corner;
  final EventStyle? events;

  static const selectedKey = 'selected';
  static const installedKey = 'installed';
  static const cornerKey = 'corner';
  static const eventsKey = 'events';

  /// 使える着せかえ（アプリに入っているもの → ストアから追加したもの）。
  List<AppTheme> get all => [
    ...builtInThemes,
    ...installed.where((t) => !builtInThemes.any((b) => b.id == t.id)),
  ];

  AppTheme get theme =>
      all.where((t) => t.id == selected).firstOrNull ?? builtInThemes.first;

  CornerStyle get effectiveCorner => corner ?? theme.corner;
  EventStyle get effectiveEvents => events ?? theme.events;

  NeoColors get colors => theme.colors(corner: corner, events: events);

  factory ThemeSettings.fromConfig(Map<String, Object?> config) {
    final installed = <AppTheme>[];
    // リストで保存する（Firestore の merge で、消したものが残らないように）
    final raw = config[installedKey];
    if (raw is List) {
      for (final e in raw) {
        try {
          final id = e is Map ? e['id'] : null;
          if (id is! String) continue;
          installed.add(parseStoreTheme(e, id: id));
        } on ThemeFormatException {
          // 壊れた着せかえは無視する
        }
      }
    }
    final selected = config[selectedKey];
    return ThemeSettings(
      selected: selected is String ? selected : defaultThemeId,
      installed: installed,
      corner: CornerStyle.byName(config[cornerKey]),
      events: EventStyle.byName(config[eventsKey]),
    );
  }

  /// 着せかえを選ぶ（デザインは、その着せかえのおすすめに戻す）。
  Map<String, Object?> select(String id) => {
    selectedKey: id,
    installedKey: _installedMap(installed),
    cornerKey: null,
    eventsKey: null,
  };

  /// ストアの着せかえを追加して、それを選ぶ。
  Map<String, Object?> install(AppTheme theme) => {
    selectedKey: theme.id,
    installedKey: _installedMap([
      ...installed.where((t) => t.id != theme.id),
      theme,
    ]),
    cornerKey: null,
    eventsKey: null,
  };

  /// 追加した着せかえを消す（選んでいたらミントに戻す）。
  Map<String, Object?> uninstall(String id) => {
    selectedKey: selected == id ? defaultThemeId : selected,
    installedKey: _installedMap(installed.where((t) => t.id != id).toList()),
    cornerKey: corner?.name,
    eventsKey: events?.name,
  };

  Map<String, Object?> withDesign({CornerStyle? corner, EventStyle? events}) =>
      {
        selectedKey: selected,
        installedKey: _installedMap(installed),
        cornerKey: (corner ?? this.corner)?.name,
        eventsKey: (events ?? this.events)?.name,
      };

  static List<Map<String, Object?>> _installedMap(List<AppTheme> themes) => [
    for (final t in themes) {'id': t.id, ...t.toMap()},
  ];
}

/// 着せかえの設定。
final themeSettingsProvider = Provider<ThemeSettings>((ref) {
  final config =
      ref.watch(addonConfigProvider).value?[themeAddonId] ?? const {};
  return ThemeSettings.fromConfig(config);
});

/// アプリ全体の色とデザイン。着せかえがオフなら、いつものミント。
final neoColorsProvider = Provider<NeoColors>((ref) {
  // サインイン前はデータを読めないので、いつもの色
  final signedIn =
      ref.watch(demoModeProvider) ||
      ref.watch(currentUserProvider).value != null;
  if (!signedIn) return NeoColors.light;
  if (!ref.watch(addonIsEnabledProvider(themeAddonId))) return NeoColors.light;
  return ref.watch(themeSettingsProvider).colors;
});

/// ストアの着せかえ（`/themes/<id>.json`）。
final storeThemeProvider = FutureProvider.autoDispose.family<AppTheme, String>((
  ref,
  id,
) async {
  final json = await ref
      .read(storePackSourceProvider)
      .fetch(id, folder: 'themes');
  return parseStoreTheme(json, id: id);
});
