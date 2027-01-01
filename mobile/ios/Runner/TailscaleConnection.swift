import Foundation
import Network
import Security

// URLSession can reject a self-signed certificate on a Tailscale IP before
// consulting its delegate. Verify this specific peer in the TLS handshake.
@MainActor
final class TailscaleConnection {
  enum Event {
    case frame(Data)
    case failure(String)
    case end
  }

  private let host: String
  private let pin: String
  private let port: NWEndpoint.Port
  private var http: TailscaleHTTP
  private let emit: (Event) -> Void
  private var connection: NWConnection?
  private var verified = false
  private var requestSent = false
  private var timeout: Task<Void, Never>?

  init?(host: String, port: UInt16, pin: String, operation: String, token: String, body: String,
        emit: @escaping (Event) -> Void) {
    guard let http = TailscaleHTTP(host: host, port: port, operation: operation, token: token, body: body),
          let endpoint = NWEndpoint.Port(rawValue: port) else { return nil }
    self.host = host
    self.port = endpoint
    self.pin = pin
    self.http = http
    self.emit = emit
  }

  func start() {
    let tls = NWProtocolTLS.Options()
    let options = tls.securityProtocolOptions
    sec_protocol_options_set_min_tls_protocol_version(options, .TLSv12)
    sec_protocol_options_set_tls_resumption_enabled(options, false)
    sec_protocol_options_set_tls_tickets_enabled(options, false)
    sec_protocol_options_set_verify_block(options, { [weak self, host, pin] _, trust, complete in
      let peer = sec_trust_copy_ref(trust).takeRetainedValue()
      let matches = ComputerTrust.matches(peer, host: host, pin: pin)
      DispatchQueue.main.async {
        guard let self, self.connection != nil else { return complete(false) }
        self.verified = matches
        complete(matches)
        if !matches { self.finish("identity") }
      }
    }, .global(qos: .userInitiated))
    let socket = NWConnection(host: NWEndpoint.Host(host), port: port, using: NWParameters(tls: tls))
    connection = socket
    socket.stateUpdateHandler = { [weak self] state in
      MainActor.assumeIsolated { self?.handle(state) }
    }
    resetTimeout()
    socket.start(queue: .main)
  }

  func cancel() {
    timeout?.cancel()
    timeout = nil
    connection?.cancel()
    connection = nil
  }

  private func finish(_ error: String? = nil) {
    guard connection != nil else { return }
    cancel()
    if let error { emit(.failure(error)) }
    emit(.end)
  }

  private func resetTimeout() {
    timeout?.cancel()
    timeout = Task { [weak self] in
      do { try await Task.sleep(nanoseconds: 18_000_000_000) } catch { return }
      self?.finish("offline")
    }
  }

  private func handle(_ state: NWConnection.State) {
    guard let connection else { return }
    switch state {
    case .ready:
      guard verified else { return finish("identity") }
      guard !requestSent else { return }
      requestSent = true
      connection.send(content: http.request, completion: .contentProcessed { [weak self] error in
        MainActor.assumeIsolated {
          if error != nil { self?.finish("offline") } else { self?.read() }
        }
      })
    case .failed, .cancelled:
      finish("offline")
    default:
      break
    }
  }

  private func read() {
    connection?.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, complete, error in
      MainActor.assumeIsolated {
        guard let self, self.connection != nil else { return }
        guard error == nil else { return self.finish("offline") }
        do {
          for frame in try self.http.receive(data ?? Data(), complete: complete) {
            self.emit(.frame(frame))
          }
        } catch {
          return self.finish("invalid")
        }
        if complete { return self.finish() }
        self.resetTimeout()
        self.read()
      }
    }
  }
}
