// ブラウザの通知の機能（web/push.js）を呼ぶ。スマホのアプリでは使わない。
export 'push_browser_stub.dart'
    if (dart.library.js_interop) 'push_browser_web.dart';
