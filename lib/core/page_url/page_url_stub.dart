/// ページの URL から、クエリ（? 以降）を消す。スマホのアプリでは何もしない。
void removePageQuery() {}

/// 始められなかったことをブラウザの画面で伝える。スマホのアプリでは使わない。
void showStartupErrorPage() {}

/// 同じタブで、別のページへ移る。スマホのアプリでは使わない。
void openPage(String url) {}

/// ホーム画面に追加したもの（PWA）として開いているか。
bool isInstalledWebApp() => false;

/// ブラウザの「インストール」の確認を、今出せるか。
bool canPromptInstall() => false;

/// ブラウザの「インストール」の確認を出す。追加したら true。
Future<bool> promptInstall() async => false;
