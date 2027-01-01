import Flutter
import UIKit

@MainActor
final class Incoming {
  static let shared = Incoming()
  private var channel: FlutterMethodChannel?
  private var pending: Any?

  func register(_ messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "newbot/inbox", binaryMessenger: messenger)
    self.channel = channel
    channel.setMethodCallHandler { [weak self] call, result in
      if call.method == "paste" {
        if let data = UIPasteboard.general.image?.jpegData(compressionQuality: 0.85), data.count <= 8_000_000 {
          result(FlutterStandardTypedData(bytes: data))
        } else {
          result(nil)
        }
        return
      }
      result(self?.pending)
      self?.pending = nil
    }
  }

  func open(_ contexts: Set<UIOpenURLContext>) {
    guard let url = contexts.first?.url else { return }
    if !url.isFileURL {
      DecisionIsland.shared.open(url)
      return
    }
    let scoped = url.startAccessingSecurityScopedResource()
    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
    do {
      let file = try FileHandle(forReadingFrom: url)
      defer { try? file.close() }
      let data = try file.read(upToCount: 8_000_001) ?? Data()
      guard !data.isEmpty, data.count <= 8_000_000 else { throw CocoaError(.fileReadTooLarge) }
      pending = ["bytes": FlutterStandardTypedData(bytes: data)]
    } catch {
      pending = FlutterError(code: "invalid", message: nil, details: nil)
    }
    channel?.invokeMethod("available", arguments: nil)
  }
}

class SceneDelegate: FlutterSceneDelegate {
  override func scene(_ scene: UIScene, willConnectTo session: UISceneSession,
                      options connectionOptions: UIScene.ConnectionOptions) {
    super.scene(scene, willConnectTo: session, options: connectionOptions)
    Incoming.shared.open(connectionOptions.urlContexts)
    if let response = connectionOptions.notificationResponse { TaskAlerts.shared.open(response) }
  }

  override func scene(_ scene: UIScene, openURLContexts contexts: Set<UIOpenURLContext>) {
    super.scene(scene, openURLContexts: contexts)
    Incoming.shared.open(contexts)
  }
}
