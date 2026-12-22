import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import 'app_platform.dart';
import 'undo.dart';

/// URL をブラウザなどで開く。開けなければメッセージを出す。
///
/// Android ではいつものブラウザ（Chrome など）で開く。アドオンストアの
/// 「ラボカレで〜」を押すとアプリが前に出てくるので、アプリの中のブラウザが残らない。
Future<void> openUrl(BuildContext context, String url) async {
  final mode = AppPlatform.current == AppPlatform.android
      ? LaunchMode.externalApplication
      : LaunchMode.platformDefault;
  var opened = false;
  try {
    opened = url.isNotEmpty && await launchUrl(Uri.parse(url), mode: mode);
  } catch (e) {
    // 開けるアプリがないときなどは、false ではなくエラーになることがある
    debugPrint('ページを開けませんでした: $e');
  }
  if (!opened && context.mounted) showMessage(context, 'ページを開けませんでした');
}
