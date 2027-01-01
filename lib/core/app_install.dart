import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'page_url/page_url.dart';
import 'undo.dart';

/// Web 版を「ホーム画面に追加」して、アプリのように使う（PWA）。スマホのアプリでは何もしない。
class AppInstall {
  const AppInstall();

  /// 追加を案内する場面か（Web 版を、ふつうのブラウザで開いている）。
  bool get available => kIsWeb && !isInstalledWebApp();

  /// ブラウザの確認を、今出せるか。
  bool get canPrompt => canPromptInstall();

  Future<bool> prompt() => promptInstall();
}

final appInstallProvider = Provider<AppInstall>((ref) => const AppInstall());

/// 「ホーム画面に追加」を始める。ブラウザの確認を出せないときは、手順を見せる。
Future<void> installWebApp(BuildContext context, AppInstall install) async {
  if (install.canPrompt) {
    final added = await install.prompt();
    if (added && context.mounted) {
      showMessage(context, '追加しました。ホーム画面の「ラボカレ」から開けます');
    }
    return;
  }
  await showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('ホーム画面に追加'),
      content: Text(
        installSteps(defaultTargetPlatform),
        style: const TextStyle(height: 1.7),
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('閉じる'),
        ),
      ],
    ),
  );
}

String installSteps(TargetPlatform platform) => switch (platform) {
  TargetPlatform.android =>
    '1. Chrome でこのページを開く\n'
        '2. 右上の「︙」を押す\n'
        '3. 「ホーム画面に追加」（または「アプリをインストール」）を押す\n\n'
        'LINE や Instagram の中で開いているときは、先に「ほかのブラウザで開く」を選んでください。',
  TargetPlatform.iOS =>
    '1. Safari でこのページを開く\n'
        '2. 共有ボタン（四角から上向きの矢印）を押す\n'
        '3. 「ホーム画面に追加」を押す',
  _ =>
    'Chrome か Edge で開き、アドレス欄の右にあるインストールのボタンを押してください。'
        'ボタンがないときは、メニューの「インストール」から追加できます。',
};
