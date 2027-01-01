import Foundation

@main
struct CheckComputerTrust {
  @MainActor static func main() async {
    let host = "127.0.0.1"
    let interrupted = ComputerTrust(host: host, pin: "test")
    for code in [URLError.cancelled, .secureConnectionFailed, .networkConnectionLost, .notConnectedToInternet] {
      precondition(interrupted.failure(URLError(code)) == "offline")
    }
    for code in [URLError.serverCertificateUntrusted, .serverCertificateHasUnknownRoot,
                 .serverCertificateNotYetValid, .serverCertificateHasBadDate, .userCancelledAuthentication] {
      precondition(interrupted.failure(URLError(code)) == "identity")
    }
    precondition(interrupted.failure(URLError(.badServerResponse)) == "invalid")

    // No network request is started. Model a rejected challenge followed by URLSession's cancellation.
    let session = URLSession(configuration: .ephemeral)
    defer { session.invalidateAndCancel() }
    guard let address = URL(string: "https://127.0.0.1:4318/bots") else { preconditionFailure() }
    let task = session.dataTask(with: address)
    let missingTrust = URLProtectionSpace(host: host, port: 4318, protocol: "https", realm: nil,
                                         authenticationMethod: NSURLAuthenticationMethodServerTrust)
    let challenge = URLAuthenticationChallenge(protectionSpace: missingTrust, proposedCredential: nil,
                                              previousFailureCount: 0, failureResponse: nil, error: nil, sender: Sender())
    let rejected = ComputerTrust(host: host, pin: "test")
    let (disposition, credential) = await rejected.urlSession(session, task: task, didReceive: challenge)
    precondition(disposition == .cancelAuthenticationChallenge && credential == nil)
    precondition(rejected.failure(URLError(.cancelled)) == "identity")
    precondition(rejected.failure(URLError(.secureConnectionFailed)) == "identity")
    precondition(interrupted.failure(URLError(.cancelled)) == "offline")
  }
}

private final class Sender: NSObject, URLAuthenticationChallengeSender {
  func use(_ credential: URLCredential, for challenge: URLAuthenticationChallenge) {}
  func continueWithoutCredential(for challenge: URLAuthenticationChallenge) {}
  func cancel(_ challenge: URLAuthenticationChallenge) {}
}
