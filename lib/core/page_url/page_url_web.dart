import 'dart:js_interop';

import 'package:web/web.dart' as web;

/// ページの URL から、クエリ（? 以降）を消す（再読み込みで同じことをくり返さないように）。
/// ハッシュ（# 以降。画面の位置）はそのまま残す。
void removePageQuery() {
  final loc = web.window.location;
  if (loc.search.isEmpty) return;
  web.window.history.replaceState(null, '', '${loc.pathname}${loc.hash}');
}

/// 始められなかったことを、ブラウザの画面（HTML）で伝える。中身は web/index.html にある。
///
/// Flutter の画面は日本語の文字データを gstatic.com から読むので、そこが止められていると
/// 文字が□になる。まさにその場面で出す画面なので、ブラウザの文字を使う。
@JS('showStartupError')
external void showStartupErrorPage();
