import Foundation
import Testing

@testable import CalendarMirror

struct CredentialsTests {
  private let file = URL.temporaryDirectory.appending(path: "\(UUID()).json")

  private func client(_ json: String) throws -> OAuthClient {
    try Data(json.utf8).write(to: file)
    defer { try? FileManager.default.removeItem(at: file) }
    return try OAuthClient(contentsOf: file)
  }

  private func accessToken(status: Int, body: String) async throws -> String {
    let google = SimulatedGoogle()
    google.answers[1] = .success((status, body))
    return try await SimulatedGoogle.credentials.accessToken(from: Google(load: google.answer))
  }

  @Test func `the Google client is read from the file that Google offers`() throws {
    let read = try client(
      """
      {
        "installed": {
          "client_id": "1-a.apps.googleusercontent.com", "project_id": "mirror",
          "auth_uri": "https://accounts.google.com/o/oauth2/auth",
          "token_uri": "https://oauth2.googleapis.com/token",
          "auth_provider_x509_cert_url": "https://www.googleapis.com/oauth2/v1/certs",
          "client_secret": "secret", "redirect_uris": ["http://localhost"]
        }
      }
      """)
    #expect(read.clientId == "1-a.apps.googleusercontent.com")
    #expect(read.clientSecret == "secret")
  }

  @Test(arguments: [
    #"{ "web": { "client_id": "1-a", "client_secret": "b", "redirect_uris": [] } }"#,
    #"{ "installed": { "client_id": "1-a" } }"#,
    #"{ "type": "service_account", "client_id": "1", "private_key": "b" }"#, "{}", "[]", "",
  ])
  func `a Google client of any other type is refused with an explanation`(json: String) throws {
    let reason = try #require(throws: Failure.self) { try client(json) }.reason
    let explanation = #"isn't the file of a Google client of the type "Desktop app"."#
    #expect(reason.hasPrefix("\(file.path) \(explanation) Create one at "))
  }

  @Test func `a missing client file is refused and named`() throws {
    let failure = try #require(throws: Failure.self) { try OAuthClient(contentsOf: file) }
    #expect(failure.reason.hasPrefix("\(file.path) can't be read: "))
  }

  @Test(arguments: [
    (
      400, "invalid_grant", "Token has been expired or revoked.",
      """
      Sign in again with "calendar-mirror signin". Google doesn't accept the sign-in
      """
    ),
    (
      401, "deleted_client", "The OAuth client was deleted.",
      """
      Sign in with "calendar-mirror signin FILE", where FILE is the file of a new Google client. \
      Google doesn't accept the current one
      """
    ),
  ])
  func `if Google no longer accepts the saved sign-in, the tool says how to sign in`(
    status: Int, error: String, description: String, advice: String
  ) async throws {
    let failure = Failure(reason: "\(advice): \(error): \(description)")
    await #expect(throws: failure) {
      try await accessToken(status: status, body: oauthError(error, description))
    }
  }

  @Test(arguments: [403, 429, 500, 503])
  func `if Google fails for another reason, signing in again isn't suggested`(
    status: Int
  ) async throws {
    let failure = Failure(reason: "Google refused the sign-in: HTTP status \(status)")
    await #expect(throws: failure) { try await accessToken(status: status, body: "") }
  }

  @Test(arguments: ["", "{}", "<html>"])
  func `if Google's answer to the sign-in can't be read, the run fails and says so`(
    body: String
  ) async throws {
    let failure = try await #require(throws: Failure.self) {
      try await accessToken(status: 200, body: body)
    }
    #expect(failure.reason.hasPrefix("Google's answer to the sign-in can't be read: "))
  }
}
