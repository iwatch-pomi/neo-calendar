import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/providers.dart';
import '../store/store_pack_service.dart';

/// アプリのアイコン（着せかえ）。
///
/// アイコンの画像はアプリに入っている必要がある（App Store のルール）。
/// iPhone では `ios/Runner/Assets.xcassets/<iosName>.appiconset`。
/// 新しいアイコンを足すときは、アプリの更新が必要。
@immutable
class AppIconOption {
  const AppIconOption(this.id, this.name, this.iosName);

  /// ストアのリンク（`neocalendar://icon/<id>`）で使う ID。
  final String id;
  final String name;

  /// iPhone の別アイコンの名前（null はいつものアイコン）。
  final String? iosName;

  String get asset => 'assets/app_icons/$id.png';
}

const appIcons = [
  AppIconOption('default', 'ミント', null),
  AppIconOption('mint-reverse', 'ミント反転', 'AppIconMintReverse'),
  AppIconOption('sakura', 'さくら', 'AppIconSakura'),
  AppIconOption('ocean', 'オーシャン', 'AppIconOcean'),
  AppIconOption('lavender', 'ラベンダー', 'AppIconLavender'),
  AppIconOption('sunset', 'サンセット', 'AppIconSunset'),
  AppIconOption('night', 'ナイト', 'AppIconNight'),
  AppIconOption('mono', 'モノクロ', 'AppIconMono'),
];

AppIconOption? appIconById(String id) =>
    isValidStoreId(id) ? appIcons.where((i) => i.id == id).firstOrNull : null;

/// アイコンを切り替える（端末ごと。iPhone だけ）。
abstract class AppIconService {
  Future<bool> supported();

  /// 今のアイコンの iosName（いつものアイコンなら null）。
  Future<String?> current();
  Future<void> set(String? iosName);
}

/// iPhone：AppDelegate.swift の `neocalendar/app_icon`。
class ChannelAppIconService implements AppIconService {
  const ChannelAppIconService();
  static const _channel = MethodChannel('neocalendar/app_icon');

  bool get _isIos => !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  @override
  Future<bool> supported() async {
    if (!_isIos) return false;
    try {
      return await _channel.invokeMethod<bool>('supported') ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  @override
  Future<String?> current() async {
    if (!_isIos) return null;
    return _channel.invokeMethod<String>('current');
  }

  @override
  Future<void> set(String? iosName) => _channel.invokeMethod('set', iosName);
}

/// デモモード・テスト：端末のアイコンは変えずに覚えておくだけ。
class MemoryAppIconService implements AppIconService {
  MemoryAppIconService({this.isSupported = true});
  final bool isSupported;
  String? iosName;

  @override
  Future<bool> supported() async => isSupported;
  @override
  Future<String?> current() async => iosName;
  @override
  Future<void> set(String? iosName) async => this.iosName = iosName;
}

final demoAppIconServiceProvider = Provider<AppIconService>(
  (ref) => MemoryAppIconService(),
);

final appIconServiceProvider = Provider<AppIconService>((ref) {
  if (ref.watch(demoModeProvider)) return ref.watch(demoAppIconServiceProvider);
  return const ChannelAppIconService();
});

/// アイコンを変えられる端末か。
final appIconSupportedProvider = FutureProvider<bool>(
  (ref) => ref.watch(appIconServiceProvider).supported(),
);

/// 今のアイコン。
final currentAppIconProvider = FutureProvider<AppIconOption>((ref) async {
  final name = await ref.watch(appIconServiceProvider).current();
  return appIcons.where((i) => i.iosName == name).firstOrNull ?? appIcons.first;
});

/// アイコンを変える。
Future<void> setAppIcon(WidgetRef ref, AppIconOption icon) async {
  await ref.read(appIconServiceProvider).set(icon.iosName);
  ref.invalidate(currentAppIconProvider);
}
