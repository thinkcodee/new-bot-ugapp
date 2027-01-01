import ActivityKit
import Flutter
import UIKit

@MainActor
final class DecisionIsland {
  static let shared = DecisionIsland()
  private var channel: FlutterMethodChannel?
  private var pending: String?
  private var updates: Task<Void, Never>?
  private var observer: Task<Void, Never>?
  private var dismissed: String?

  func register(_ messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "newbot/island", binaryMessenger: messenger)
    self.channel = channel
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self, #available(iOS 16.2, *) else { result(nil); return }
      switch call.method {
      case "take":
        result(self.pending)
        self.pending = nil
      case "sync", "end":
        let data = call.arguments as? [String: Any] ?? [:]
        let previous = self.updates
        self.updates = Task {
          await previous?.value
          result(await self.apply(data, end: call.method == "end"))
        }
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  func open(_ url: URL) {
    guard #available(iOS 16.2, *),
          let activity = Activity<DecisionAttributes>.activities.first(where: {
            $0.attributes.destination == url
          }) else { return }
    pending = activity.attributes.token
    channel?.invokeMethod("available", arguments: nil)
  }

  private var hasIslandSpace: Bool {
    guard UIDevice.current.userInterfaceIdiom == .phone else { return false }
    // UIKit exposes safe-area geometry, not the presence of Dynamic Island.
    return UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
      .contains { ($0.keyWindow?.safeAreaInsets.top ?? 0) >= 59 }
  }

  @available(iOS 16.2, *)
  private func apply(_ data: [String: Any], end: Bool) async -> Bool {
    typealias Live = Activity<DecisionAttributes>
    let token = data["token"] as? String
    if end {
      for activity in Live.activities where token == nil || token == activity.attributes.token {
        await activity.end(nil, dismissalPolicy: .immediate)
      }
      return false
    }
    guard let token, token != dismissed,
          let count = data["count"] as? Int, count > 0,
          let summary = data["summary"] as? String,
          let refresh = data["refresh"] as? String,
          let view = data["view"] as? String else { return false }
    let enabled = hasIslandSpace && ActivityAuthorizationInfo().areActivitiesEnabled
    for activity in Live.activities where !enabled || activity.attributes.token != token {
      await activity.end(nil, dismissalPolicy: .immediate)
    }
    guard enabled else { return false }
    let state = DecisionAttributes.ContentState(count: count, summary: summary, refresh: refresh, view: view)
    let content = ActivityContent(state: state, staleDate: Date().addingTimeInterval(300))
    if let current = Live.activities.first(where: { $0.attributes.token == token }) {
      await current.update(content)
      return current.activityState == .active
    }
    do {
      let activity = try Live.request(attributes: DecisionAttributes(token: token), content: content)
      observer?.cancel()
      observer = Task { [weak self] in
        for await state in activity.activityStateUpdates {
          if state == .dismissed || state == .ended {
            if state == .dismissed { self?.dismissed = token }
            self?.channel?.invokeMethod("ended", arguments: token)
            return
          }
        }
      }
      return true
    } catch {
      return false
    }
  }
}
