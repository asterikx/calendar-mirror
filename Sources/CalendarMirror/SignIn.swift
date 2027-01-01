import AppKit
import CryptoKit
import LocalAuthentication

struct SignIn {
  var google = Google()
  var keychain = Keychain()
  var authenticate: () async throws(any Error) -> Bool = {
    try await LAContext().evaluatePolicy(
      .deviceOwnerAuthentication, localizedReason: "sign in to Google")
  }
  var open: @Sendable (URL) -> Void = { page in
    print("Sign in to Google in your browser. If it didn't open, use this link:\n\n\(page)\n")
    NSWorkspace.shared.open(page)
  }

  func run(client newClient: OAuthClient?) async throws(Failure) {
    let client = if let newClient { newClient } else { try keychain.credentials().client }
    do {
      guard try await authenticate() else { throw LAError(.authenticationFailed) }
    } catch {
      throw Failure(
        reason: "Signing in needs Touch ID or your password: \(error.localizedDescription)")
    }
    try keychain.save(await credentials(for: client))
  }

  func credentials(for client: OAuthClient) async throws(Failure) -> Credentials {
    let state = randomText()
    let codeVerifier = randomText()
    let query = [
      "client_id": client.clientId,
      "code_challenge": Data(SHA256.hash(data: Data(codeVerifier.utf8))).base64URLEncoded,
      "code_challenge_method": "S256",
      "response_type": "code",
      "scope": "https://www.googleapis.com/auth/calendar.events.owned",
      "state": state,
    ]
    let redirect = try await Redirect.receive(state: state) { [open] uri in
      let page = URL(staticString: "https://accounts.google.com/o/oauth2/v2/auth")
      open(page.appending(queryItems: query.merging(["redirect_uri": uri]) { $1 }.queryItems))
    }
    guard let code = redirect.query["code"] else {
      let error = redirect.query["error"] ?? "no code"
      throw Failure(reason: "The sign-in was refused in the browser: \(error)")
    }
    let grant = [
      "code": code,
      "code_verifier": codeVerifier,
      "grant_type": "authorization_code",
      "redirect_uri": redirect.uri,
    ]
    return try await Credentials(client: client, grant: grant, from: google)
  }
}

private func randomText() -> String {
  Data((0..<32).map { _ in UInt8.random(in: .min ... .max) }).base64URLEncoded
}

extension Data {
  fileprivate var base64URLEncoded: String {
    base64EncodedString(options: [.base64URLAlphabet, .omitPaddingCharacter])
  }
}
