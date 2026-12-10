import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import 'undo.dart';

/// URL をブラウザなどで開く。開けなければメッセージを出す。
Future<void> openUrl(BuildContext context, String url) async {
  if (url.isEmpty || !await launchUrl(Uri.parse(url))) {
    if (context.mounted) showMessage(context, 'ページを開けませんでした');
  }
}
