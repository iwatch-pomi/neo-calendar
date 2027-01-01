import 'dart:js_interop';

import 'package:web/web.dart' as web;

/// ページの URL から、クエリ（? 以降）を消す（再読み込みで同じことをくり返さないように）。
/// ハッシュ（# 以降。画面の位置）はそのまま残す。
void removePageQuery() {
  final loc = web.window.location;
  if (loc.search.isEmpty) return;
  // 今の state を渡す。Flutter が画面の履歴の情報を入れているので、空にすると次に画面を開いたときに失敗する
  final history = web.window.history;
  history.replaceState(history.state, '', '${loc.pathname}${loc.hash}');
}

/// 始められなかったことを、ブラウザの画面（HTML）で伝える。中身は web/index.html にある。
///
/// Flutter の画面は日本語の文字データを gstatic.com から読むので、そこが止められていると
/// 文字が□になる。まさにその場面で出す画面なので、ブラウザの文字を使う。
@JS('showStartupError')
external void showStartupErrorPage();

/// 同じタブで、別のページ（Stripe の支払いの画面）へ移る。
/// 新しいタブにすると、ブラウザのポップアップの制限で開けないことがある。
void openPage(String url) => web.window.location.assign(url);

/// ホーム画面に追加したもの（PWA）として開いているか。
bool isInstalledWebApp() =>
    web.window.matchMedia('(display-mode: standalone)').matches ||
    _iosStandalone.isA<JSBoolean>() && (_iosStandalone as JSBoolean).toDart;

/// iPhone の Safari だけにある、ホーム画面から開いたかどうか。
@JS('navigator.standalone')
external JSAny? get _iosStandalone;

/// web/index.html が取っておいた「インストール」の確認（beforeinstallprompt）。
@JS('canInstallApp')
external bool canPromptInstall();

@JS('installApp')
external JSPromise<JSBoolean> _installApp();

Future<bool> promptInstall() async => (await _installApp().toDart).toDart;
