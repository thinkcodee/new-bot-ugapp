import UserNotifications
import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private let pairing = PhonePairing()
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    UNUserNotificationCenter.current().delegate = TaskAlerts.shared
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    TaskAlerts.shared.register(engineBridge.applicationRegistrar.messenger())
    DecisionIsland.shared.register(engineBridge.applicationRegistrar.messenger())
    Incoming.shared.register(engineBridge.applicationRegistrar.messenger())
    PhonePlatform.register(engineBridge.applicationRegistrar.messenger())
    pairing.register(engineBridge.applicationRegistrar.messenger())
  }
}

@MainActor
final class TaskAlerts: NSObject, UNUserNotificationCenterDelegate {
  static let shared = TaskAlerts()
  private let center = UNUserNotificationCenter.current()
  private var channel: FlutterMethodChannel?
  private var token: String?
  private let reminder = "newbot.task.reminder"

  func register(_ messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "newbot/alerts", binaryMessenger: messenger)
    self.channel = channel
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self else { result(nil); return }
      switch call.method {
      case "take":
        result(self.token)
        self.token = nil
      case "request":
        self.center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
          DispatchQueue.main.async { result(granted) }
        }
      case "allowed":
        self.center.getNotificationSettings { settings in
          let allowed = [.authorized, .provisional, .ephemeral].contains(settings.authorizationStatus)
          DispatchQueue.main.async { result(allowed) }
        }
      case "cancel":
        self.center.removePendingNotificationRequests(withIdentifiers: [self.reminder])
        self.center.removeDeliveredNotifications(withIdentifiers: [self.reminder])
        result(nil)
      case "clear":
        self.center.removeAllPendingNotificationRequests()
        self.center.removeAllDeliveredNotifications()
        self.token = nil
        result(nil)
      case "schedule", "show":
        guard let data = call.arguments as? [String: String],
              let token = data["token"], let title = data["title"], let body = data["body"]
        else { result(nil); return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.userInfo = ["route": token]
        content.sound = .default
        let later = call.method == "schedule"
        let trigger = later ? UNTimeIntervalNotificationTrigger(timeInterval: 300, repeats: false) : nil
        self.center.add(UNNotificationRequest(identifier: later ? self.reminder : token,
                                              content: content, trigger: trigger)) { _ in
          DispatchQueue.main.async { result(nil) }
        }
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  func open(_ response: UNNotificationResponse) {
    if let value = response.notification.request.content.userInfo["route"] as? String {
      token = value
      channel?.invokeMethod("available", arguments: nil)
    }
  }

  nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                           didReceive response: UNNotificationResponse,
                                           withCompletionHandler completionHandler: @escaping () -> Void) {
    DispatchQueue.main.async {
      self.open(response)
      completionHandler()
    }
  }
}
