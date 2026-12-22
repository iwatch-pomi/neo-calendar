import 'package:web/web.dart' as web;

/// ページの URL から、クエリ（? 以降）を消す（再読み込みで同じことをくり返さないように）。
/// ハッシュ（# 以降。画面の位置）はそのまま残す。
void removePageQuery() {
  final loc = web.window.location;
  if (loc.search.isEmpty) return;
  web.window.history.replaceState(null, '', '${loc.pathname}${loc.hash}');
}

/// 始められなかったことを、ブラウザの画面（HTML）で伝える。
///
/// Flutter の画面は日本語の文字データを gstatic.com から読むので、そこが止められていると
/// 文字が□になる。まさにその場面で出す画面なので、ブラウザの文字を使う。
void showStartupErrorPage() {
  final doc = web.document;
  web.HTMLElement add(web.HTMLElement parent, String tag, String css) {
    final e = doc.createElement(tag) as web.HTMLElement;
    e.style.cssText = css;
    parent.appendChild(e);
    return e;
  }

  final page = add(
    doc.body!,
    'main',
    'position:fixed;inset:0;display:flex;flex-direction:column;align-items:center;'
        'justify-content:center;padding:24px;background:#fff;color:#202124;text-align:center;'
        'font-family:system-ui,"Hiragino Sans","Yu Gothic UI",Meiryo,sans-serif',
  )..id = 'startup-error';
  add(page, 'h1', 'font-size:20px;margin:0 0 12px').textContent =
      'ラボカレを開けませんでした';
  add(
    page,
    'p',
    'max-width:360px;margin:0 0 24px;font-size:14px;line-height:1.8;color:#5f6368',
  ).textContent = 'サーバーにつながりませんでした。通信を確かめて、読み込み直してください。'
      '何度も出るときは、広告ブロックなどの拡張機能をこのサイトだけオフにしてお試しください。';
  final button =
      add(
          page,
          'button',
          'padding:12px 24px;border:0;border-radius:24px;background:#18A783;color:#fff;'
              'font-size:15px;font-weight:600;cursor:pointer',
        )
        ..textContent = '読み込み直す'
        ..setAttribute('type', 'button');
  button.onClick.listen((_) => web.window.location.reload());
}
