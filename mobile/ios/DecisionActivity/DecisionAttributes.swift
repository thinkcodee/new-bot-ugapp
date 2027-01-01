import ActivityKit
import Foundation

@available(iOS 16.2, *)
struct DecisionAttributes: ActivityAttributes {
  struct ContentState: Codable, Hashable {
    let count: Int
    let summary: String
    let refresh: String
    let view: String
  }

  let token: String
  var destination: URL? { URL(string: "newbot-island://decisions/\(token)") }
}
