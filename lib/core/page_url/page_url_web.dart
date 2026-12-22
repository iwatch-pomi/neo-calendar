import 'package:web/web.dart' as web;

/// ページの URL から、クエリ（? 以降）を消す（再読み込みで同じことをくり返さないように）。
/// ハッシュ（# 以降。画面の位置）はそのまま残す。
void removePageQuery() {
  final loc = web.window.location;
  if (loc.search.isEmpty) return;
  web.window.history.replaceState(null, '', '${loc.pathname}${loc.hash}');
}
