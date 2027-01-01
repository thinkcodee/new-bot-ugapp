import Flutter
import Foundation
import Network

@MainActor
final class MobileConnection: NSObject, FlutterStreamHandler {
  private let port: UInt16 = 4318
  private var remote: TailscaleConnection?
  private var reading: Task<Void, Never>?

  private func accepts(_ host: String, operation: String) -> Bool {
    guard let address = IPv4Address(host) else { return false }
    let parts = Array(address.rawValue)
    guard parts.map({ String($0) }).joined(separator: ".") == host else { return false }
    if parts[0] == 100 {
      return operation != "pair" && (64...127).contains(parts[1]) &&
        !(parts[1] == 100 && (parts[2] == 0 || parts[2] == 100)) &&
        !(parts[1] == 115 && (92...93).contains(parts[2]))
    }
    return host == "127.0.0.1" || parts[0] == 10 ||
      (parts[0] == 192 && parts[1] == 168) || (parts[0] == 172 && (16...31).contains(parts[1]))
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    remote?.cancel()
    remote = nil
    reading?.cancel()
    reading = nil
    return nil
  }

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
    _ = onCancel(withArguments: nil)
    guard let fields = arguments as? [String: String],
          let operation = fields["operation"], ["pair", "bots", "forget", "action"].contains(operation),
          let host = fields["host"], accepts(host, operation: operation),
          let pin = fields["pin"], let body = fields["body"],
          let url = URL(string: "https://\(host):\(port)/\(operation)") else {
      events(FlutterError(code: "invalid", message: nil, details: nil))
      events(FlutterEndOfEventStream)
      return nil
    }
    if host.hasPrefix("100.") {
      let deliver: (TailscaleConnection.Event) -> Void = { [weak self] event in
        switch event {
        case .frame(let data): events(FlutterStandardTypedData(bytes: data))
        case .failure(let code): events(FlutterError(code: code, message: nil, details: nil))
        case .end:
          self?.remote = nil
          events(FlutterEndOfEventStream)
        }
      }
      guard let token = fields["token"],
            let connection = TailscaleConnection(host: host, port: port, pin: pin, operation: operation,
                                                 token: token, body: body, emit: deliver) else {
        deliver(.failure("invalid"))
        deliver(.end)
        return nil
      }
      remote = connection
      connection.start()
      return nil
    }
    var request = URLRequest(url: url)
    request.httpMethod = "POST"
    request.httpBody = Data(body.utf8)
    request.timeoutInterval = operation == "pair" ? 125 : 18
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    if let token = fields["token"] {
      request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
    }
    let delegate = ComputerTrust(host: host, pin: pin)
    reading = Task {
      let config = URLSessionConfiguration.ephemeral
      config.allowsCellularAccess = false
      config.urlCache = nil
      config.httpCookieStorage = nil
      config.urlCredentialStorage = nil
      config.tlsMinimumSupportedProtocolVersion = .TLSv12
      let session = URLSession(configuration: config, delegate: delegate, delegateQueue: nil)
      defer { session.invalidateAndCancel() }
      do {
        let (bytes, response) = try await session.bytes(for: request, delegate: delegate)
        guard let http = response as? HTTPURLResponse, response.url == url else {
          throw URLError(.badServerResponse)
        }
        let streaming = http.statusCode == 200 && operation == "bots"
        guard response.mimeType == (streaming ? "text/event-stream" : "application/json") else {
          throw URLError(.badServerResponse)
        }
        var data = Data()
        for try await byte in bytes {
          try Task.checkCancellation()
          if streaming && byte == 10 {
            if data.starts(with: "data: ".utf8) {
              events(FlutterStandardTypedData(bytes: data.dropFirst(6)))
            }
            data.removeAll(keepingCapacity: true)
          } else {
            guard data.count < 1048576 else { throw URLError(.dataLengthExceedsMaximum) }
            data.append(byte)
          }
        }
        if Task.isCancelled { return }
        if !streaming { events(FlutterStandardTypedData(bytes: data)) }
        events(FlutterEndOfEventStream)
      } catch {
        if Task.isCancelled { return }
        events(FlutterError(code: delegate.failure(error), message: nil, details: nil))
        events(FlutterEndOfEventStream)
      }
    }
    return nil
  }
}
