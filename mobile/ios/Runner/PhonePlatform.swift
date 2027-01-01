import Flutter
import Foundation

@MainActor
enum PhonePlatform {
  static func register(_ messenger: FlutterBinaryMessenger) {
    FlutterMethodChannel(name: "newbot/phone", binaryMessenger: messenger)
      .setMethodCallHandler { call, reply in
        switch call.method {
        case "version":
          let bundle = Bundle.main
          let name = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
          let build = bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""
          reply("\(name) (\(build))")
        case "database":
          do {
            var folder = try FileManager.default.url(for: .applicationSupportDirectory,
              in: .userDomainMask, appropriateFor: nil, create: true)
              .appendingPathComponent("Phone", isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
              attributes: [.protectionKey: FileProtectionType.complete])
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try folder.setResourceValues(values)
            reply(folder.appendingPathComponent("phone.db").path)
          } catch {
            reply(FlutterError(code: "storage", message: nil, details: nil))
          }
        default:
          reply(FlutterMethodNotImplemented)
        }
      }
  }
}
