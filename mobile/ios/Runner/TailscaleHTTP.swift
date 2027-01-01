import CFNetwork
import Foundation
import Network

// One request per pinned TLS connection. HTTP/1.0 without TE makes Node delimit
// the response by EOF, including for the long-lived /bots stream.
struct TailscaleHTTP {
  let request: Data
  private let bots: Bool
  private var pending = Data()
  private var streaming: Bool?
  private var length: Int?
  private var finished = false
  private static let headerLimit = 4096
  private static let frameLimit = 1 << 20

  init?(host: String, port: UInt16, operation: String, token: String, body: String) {
    guard IPv4Address(host) != nil, host.utf8.allSatisfy({ $0 == 46 || (48...57).contains($0) }),
          port > 0, ["bots", "forget", "action"].contains(operation),
          token.utf8.count == 43,
          token.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }),
          (1...(operation == "action" ? 16384 : 2048)).contains(body.utf8.count) else { return nil }
    bots = operation == "bots"
    let headers = [
      "POST /\(operation) HTTP/1.0", "Host: \(host):\(port)", "Connection: close",
      "Content-Type: application/json", "Content-Length: \(body.utf8.count)",
      "Authorization: Bearer \(token)", "", "",
    ]
    request = Data((headers.joined(separator: "\r\n") + body).utf8)
  }

  mutating func receive(_ data: Data, complete: Bool) throws -> [Data] {
    guard !finished else { throw URLError(.badServerResponse) }
    finished = complete
    var bytes = data[...]
    while streaming == nil {
      guard let byte = bytes.popFirst() else {
        if complete { throw URLError(.badServerResponse) }
        return []
      }
      guard pending.count < Self.headerLimit else { throw URLError(.dataLengthExceedsMaximum) }
      pending.append(byte)
      if byte == 10 && pending.suffix(4).elementsEqual("\r\n\r\n".utf8) {
        try parseHeaders()
        pending.removeAll()
      }
    }
    if streaming == false {
      guard bytes.count <= (length ?? Self.frameLimit) - pending.count else {
        throw URLError(.dataLengthExceedsMaximum)
      }
      pending.append(bytes)
      if !complete { return [] }
      guard !pending.isEmpty, length == nil || length == pending.count else {
        throw URLError(.badServerResponse)
      }
      return [pending]
    }

    // NewBot sends one JSON line per event. Leave schema and sequence checks to Dart.
    var frames: [Data] = []
    while !bytes.isEmpty {
      let end = bytes.firstIndex(of: 10) ?? bytes.endIndex
      let part = bytes[..<end]
      guard part.count <= Self.frameLimit - pending.count else { throw URLError(.dataLengthExceedsMaximum) }
      pending.append(part)
      if end == bytes.endIndex { break }
      bytes = bytes[(end + 1)...]
      if pending.last == 13 { pending.removeLast() }
      if pending.starts(with: "data: ".utf8), pending.count > 6 {
        frames.append(Data(pending.dropFirst(6)))
      } else if !pending.isEmpty && pending.first != 58 {
        throw URLError(.badServerResponse)
      }
      pending.removeAll(keepingCapacity: true)
    }
    if complete && !pending.isEmpty { throw URLError(.badServerResponse) }
    return frames
  }

  private mutating func parseHeaders() throws {
    let message = CFHTTPMessageCreateEmpty(nil, false).takeRetainedValue()
    let bytes = [UInt8](pending)
    guard CFHTTPMessageAppendBytes(message, bytes, bytes.count),
          CFHTTPMessageIsHeaderComplete(message) else { throw URLError(.badServerResponse) }
    func header(_ name: String) -> String? {
      CFHTTPMessageCopyHeaderFieldValue(message, name as CFString)?.takeRetainedValue() as String?
    }
    let status = CFHTTPMessageGetResponseStatusCode(message)
    let stream = bots && status == 200
    guard status == 200 || (400...599).contains(status),
          header("Transfer-Encoding") == nil, header("Content-Encoding") == nil,
          header("Content-Type")?.lowercased() == (stream ? "text/event-stream" : "application/json")
    else { throw URLError(.badServerResponse) }
    if let value = header("Content-Length") {
      guard !stream, let count = Int(value), value == String(count),
            (1...Self.frameLimit).contains(count) else { throw URLError(.badServerResponse) }
      length = count
    }
    streaming = stream
  }
}
