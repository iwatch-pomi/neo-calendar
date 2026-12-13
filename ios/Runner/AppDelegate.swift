import Flutter
import UIKit
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  /// アドオン「着せかえ」のアプリアイコンの切り替え（Dart の AppIconService）。
  private var appIconChannel: FlutterMethodChannel?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // 予定の通知（flutter_local_notifications）：アプリを開いているときも通知を出し、押されたことを受け取る
    UNUserNotificationCenter.current().delegate = self as? UNUserNotificationCenterDelegate
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let channel = FlutterMethodChannel(
      name: "neocalendar/app_icon",
      binaryMessenger: engineBridge.applicationRegistrar.messenger())
    channel.setMethodCallHandler { call, result in
      AppDelegate.handleAppIcon(call, result: result)
    }
    appIconChannel = channel
  }

  /// 別のアイコンは Assets.xcassets の AppIcon<名前>.appiconset（nil でいつものアイコン）。
  private static func handleAppIcon(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let app = UIApplication.shared
    switch call.method {
    case "supported":
      result(app.supportsAlternateIcons)
    case "current":
      result(app.alternateIconName)
    case "set":
      let name = call.arguments as? String
      app.setAlternateIconName(name) { error in
        DispatchQueue.main.async {
          if let error = error {
            result(FlutterError(code: "failed", message: error.localizedDescription, details: nil))
          } else {
            result(nil)
          }
        }
      }
    default:
      result(FlutterMethodNotImplemented)
    }
  }
}
