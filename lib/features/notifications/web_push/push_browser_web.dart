import 'dart:js_interop';

import 'push_browser_base.dart';

PushBrowser createPushBrowser() => _WebPushBrowser();

/// web/push.js が作る `window.labcalePush`。
@JS('labcalePush')
external _Push? get _push;

extension type _Push._(JSObject _) implements JSObject {
  external bool supported();
  external String permission();
  external JSPromise<JSString> request();
  external String timeZone();
  external JSPromise<JSString> subscribe(String publicKey);
  external JSPromise<JSString> unsubscribe();
  external void onOpen(JSFunction callback);
}

class _WebPushBrowser implements PushBrowser {
  @override
  bool get supported => _push?.supported() ?? false;

  @override
  String get permission => _push?.permission() ?? 'denied';

  @override
  Future<String> requestPermission() async =>
      (await _push!.request().toDart).toDart;

  @override
  String get timeZone => _push?.timeZone() ?? '';

  @override
  Future<String> subscribe(String publicKey) async =>
      (await _push!.subscribe(publicKey).toDart).toDart;

  @override
  Future<String> unsubscribe() async =>
      (await _push?.unsubscribe().toDart)?.toDart ?? '';

  @override
  void onOpen(void Function(String day) callback) =>
      _push?.onOpen(((JSString day) => callback(day.toDart)).toJS);
}
