import Foundation

@main
struct CheckTailscaleHTTP {
  private static let credential = String(repeating: "A", count: 40) + "_-A"
  private static let stream = "HTTP/1.1 200 OK\r\nContent-Type: text/event-stream\r\nConnection: close\r\n\r\n"
  private static let json = "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\n"

  private static func make(_ operation: String = "bots", host: String = "100.80.0.2",
                           token: String = credential,
                           body: String = #"{"versions":[1],"capability":"botNames"}"#) -> TailscaleHTTP? {
    TailscaleHTTP(host: host, port: 4318, operation: operation, token: token, body: body)
  }

  private static func rejects(_ response: String, operation: String = "action", line: UInt = #line) {
    var parser = make(operation)!
    do {
      _ = try parser.receive(Data(response.utf8), complete: true)
      preconditionFailure("Unexpected HTTP response accepted", line: line)
    } catch {}
  }

  static func main() throws {
    let body = #"{"kind":"send","botId":"bot1","operation":"1234567890abcdef1234567890abcdef","text":"你好"}"#
    var action = make("action", body: body)!
    let expected = "POST /action HTTP/1.0\r\nHost: 100.80.0.2:4318\r\nConnection: close\r\n" +
      "Content-Type: application/json\r\nContent-Length: \(body.utf8.count)\r\n" +
      "Authorization: Bearer \(credential)\r\n\r\n\(body)"
    precondition(action.request == Data(expected.utf8))
    precondition(make("pair") == nil && make("bots\r\nX: a") == nil)
    precondition(make(host: "100.80.0.2\r\nX: a") == nil)
    precondition(make(token: String(credential.dropLast())) == nil)
    precondition(make(token: String(credential.dropLast(2)) + "\r\n") == nil)
    precondition(make(body: "") == nil && make(body: String(repeating: "a", count: 2049)) == nil)
    precondition(make("action", body: String(repeating: "a", count: 16385)) == nil)

    let removed = #"{"kind":"removed"}"#
    var forget = make("forget")!
    let early = try forget.receive(Data((json + "\r\n" + removed).utf8), complete: false)
    let final = try forget.receive(Data(), complete: true)
    precondition(early.isEmpty && final == [Data(removed.utf8)])
    let sized = try action.receive(Data((json + "Content-Length: 2\r\n\r\n{}").utf8), complete: true)
    precondition(sized == [Data("{}".utf8)])
    let revoked = #"{"kind":"error","error":"revoked"}"#
    let unauthorized = "HTTP/1.1 401 Unauthorized\r\ncontent-type: application/json\r\n\r\n"
    var denied = make()!
    let error = try denied.receive(Data((unauthorized + revoked).utf8), complete: true)
    precondition(error == [Data(revoked.utf8)])

    let event = #"{"kind":"bots","protocol":1,"botNames":1,"seq":0,"bots":[{"id":"bot1","name":"中文"}]}"#
    var bots = make()!
    var frames: [Data] = []
    for byte in (stream + ": alive\n\ndata: \(event)\n\n").utf8 {
      frames += try bots.receive(Data([byte]), complete: false)
    }
    precondition(frames == [Data(event.utf8)])
    let tail = ": alive\r\n\r\ndata: \(event)\r\n\r\ndata: \(revoked)\n\n"
    let last = try bots.receive(Data(tail.utf8), complete: true)
    precondition(last == [Data(event.utf8), Data(revoked.utf8)])
    var split = make()!
    let first = try split.receive(Data((stream + "data: \(event)\n\ndata: {").utf8), complete: false)
    let second = try split.receive(Data((revoked.dropFirst() + "\n\n").utf8), complete: true)
    precondition(first == [Data(event.utf8)] && second == [Data(revoked.utf8)])

    rejects("HTTP/1.1 302 Found\r\nLocation: https://example.com/\r\nContent-Type: application/json\r\n\r\n{}")
    rejects(json + "Transfer-Encoding: chunked\r\n\r\n2\r\n{}\r\n0\r\n\r\n")
    rejects(json + "Content-Encoding: gzip\r\n\r\n{}")
    rejects(json + "Content-Length: 3\r\n\r\n{}")
    rejects(json + "Content-Length: 1\r\n\r\n{}")
    rejects(json + "Content-Length: 2\r\nContent-Length: 3\r\n\r\n{}")
    rejects(json + "\r\n{}", operation: "bots")
    rejects(stream + ": alive\n\n")
    rejects(stream + "data: {", operation: "bots")
    rejects(json)
    rejects(json + "X: " + String(repeating: "a", count: 4096) + "\r\n\r\n{}")
    let limit = 1 << 20
    rejects(json + "\r\n" + String(repeating: "a", count: limit + 1))
    rejects(stream + "data: " + String(repeating: "a", count: limit - 5) + "\n\n", operation: "bots")
    var large = make()!
    let line = "data: \"" + String(repeating: "a", count: limit - 8) + "\"\n\n"
    let both = try large.receive(Data((stream + line + line).utf8), complete: true)
    precondition(both.map(\.count) == [limit - 6, limit - 6])
  }
}
