import CryptoKit
import Foundation
import Security

@MainActor
final class ComputerTrust: NSObject, URLSessionTaskDelegate {
  private var rejected = false
  private let host: String
  private let pin: String

  init(host: String, pin: String) {
    self.host = host
    self.pin = pin
  }

  nonisolated func urlSession(
    _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void
  ) {
    completionHandler(nil)
  }

  nonisolated func urlSession(
    _ session: URLSession, task: URLSessionTask, didReceive challenge: URLAuthenticationChallenge
  ) async -> (URLSession.AuthChallengeDisposition, URLCredential?) {
    let protection = challenge.protectionSpace
    guard protection.authenticationMethod == NSURLAuthenticationMethodServerTrust,
          protection.host == host,
          let trust = protection.serverTrust,
          Self.matches(trust, host: host, pin: pin) else {
      await MainActor.run { rejected = true }
      return (.cancelAuthenticationChallenge, nil)
    }
    return (.useCredential, URLCredential(trust: trust))
  }

  nonisolated static func matches(_ trust: SecTrust, host: String, pin: String) -> Bool {
    guard SecTrustSetNetworkFetchAllowed(trust, false) == errSecSuccess,
          let chain = SecTrustCopyCertificateChain(trust) as? [SecCertificate],
          let leaf = chain.first,
          let key = SecCertificateCopyKey(leaf),
          let bytes = SecKeyCopyExternalRepresentation(key, nil) as Data?,
          bytes.count == 65,
          Data(SHA256.hash(data: bytes)).base64EncodedString() == pin,
          SecTrustSetPolicies(trust, SecPolicyCreateSSL(true, host as CFString)) == errSecSuccess,
          SecTrustSetAnchorCertificates(trust, [leaf] as CFArray) == errSecSuccess,
          SecTrustSetAnchorCertificatesOnly(trust, true) == errSecSuccess,
          SecTrustEvaluateWithError(trust, nil) else { return false }
    return true
  }

  func failure(_ error: Error) -> String {
    // A rejected challenge and a network cancellation can both surface as URLError.cancelled.
    if rejected { return "identity" }
    switch (error as? URLError)?.code {
    case .userCancelledAuthentication, .serverCertificateUntrusted, .serverCertificateHasUnknownRoot,
         .serverCertificateNotYetValid, .serverCertificateHasBadDate:
      return "identity"
    case .badServerResponse, .dataLengthExceedsMaximum:
      return "invalid"
    default:
      return "offline"
    }
  }
}
