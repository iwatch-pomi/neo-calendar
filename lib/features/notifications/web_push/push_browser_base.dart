/// ブラウザの通知の機能。テストでは偽物に差し替える。
abstract class PushBrowser {
  /// このブラウザで通知を使えるか（iPhone は、ホーム画面に追加したときだけ使える）。
  bool get supported;

  /// 'granted'（許可）／'denied'（拒否）／'default'（まだ決めていない）
  String get permission;

  Future<String> requestPermission();

  /// 端末のタイムゾーン（Asia/Tokyo など）。
  String get timeZone;

  /// この端末の宛先を作り、JSON で返す。
  Future<String> subscribe(String publicKey);

  /// 宛先をやめて、やめた宛先を返す（なければ空）。
  Future<String> unsubscribe();

  /// 通知を押したら、予定の日（yyyy-mm-dd）を渡す。
  void onOpen(void Function(String day) callback);
}
