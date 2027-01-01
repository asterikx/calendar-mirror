import Foundation
import LocalAuthentication
import Testing

@testable import CalendarMirror

@Suite(.timeLimit(.minutes(1)))
struct SignInTests {
  private func signIn(
    answers: SimulatedGoogle.Answers = [:],
    browser addresses: (_ page: URL) async throws -> [URL],
    command: @escaping @Sendable (SignIn) async throws -> Credentials = {
      try await $0.credentials(for: SimulatedGoogle.client)
    }
  ) async throws -> (credentials: Credentials, page: URL, shown: [String]) {
    let google = SimulatedGoogle()
    google.answers = answers
    let (pages, continuation) = AsyncStream<URL>.makeStream()
    let signIn = SignIn(google: Google(load: google.answer), open: { continuation.yield($0) })
    async let credentials = command(signIn)
    let page = try #require(await pages.first { _ in true })
    var shown: [String] = []
    for address in try await addresses(page) {
      let (data, _) = try await URLSession(configuration: .ephemeral).data(from: address)
      shown.append(String(decoding: data, as: UTF8.self))
    }
    return (try await credentials, page, shown)
  }

  private func accept(_ page: URL) throws -> [URL] {
    [try SimulatedGoogle.redirect(from: page)]
  }

  private func redirectURI(of page: URL) throws -> URL {
    try #require(URLRequest(url: page).query["redirect_uri"].flatMap(URL.init(string:)))
  }

  @Test func `the sign-in in the browser gives the tool access to the calendar`() async throws {
    let credentials = try await signIn(browser: accept).credentials
    #expect(credentials == SimulatedGoogle.credentials)
    let google = Google(load: SimulatedGoogle().answer)
    let accessToken = try await credentials.accessToken(from: google)
    let calendar = GoogleCalendar(id: "primary", accessToken: accessToken, google: google)
    #expect(try await calendar.events() == [])
  }

  @Test(arguments: [nil, LAError.userCancel])
  func `macOS asks for Touch ID or the password first`(error: LAError.Code?) async throws {
    let temporary = TemporaryKeychain()
    let signIn = SignIn(
      keychain: temporary.keychain,
      authenticate: {
        guard let error else { return false }
        throw LAError(error)
      }, open: { _ in Issue.record("Google's page was opened.") })
    let failure = try await #require(throws: Failure.self) {
      try await signIn.run(client: SimulatedGoogle.client)
    }
    #expect(failure.reason.hasPrefix("Signing in needs Touch ID or your password: "))
  }

  @Test(arguments: [
    (SimulatedGoogle.client, nil),
    (OAuthClient(clientId: "old", clientSecret: "old"), SimulatedGoogle.client),
  ])
  func `signing in again replaces the saved sign-in, with a new client or the saved one`(
    saved: OAuthClient, new: OAuthClient?
  ) async throws {
    let temporary = TemporaryKeychain()
    let keychain = temporary.keychain
    try keychain.save(Credentials(client: saved, refreshToken: "old"))
    let credentials = try await signIn(
      browser: accept,
      command: { signIn in
        var signIn = signIn
        signIn.keychain = keychain
        signIn.authenticate = { true }
        try await signIn.run(client: new)
        return try keychain.credentials()
      }
    ).credentials
    #expect(credentials == SimulatedGoogle.credentials)
  }

  @Test func `the tool asks for events in calendars the account owns and nothing else`()
    async throws
  {
    let page = try await signIn(browser: accept).page
    let scope = URLRequest(url: page).query["scope"]
    #expect(scope == "https://www.googleapis.com/auth/calendar.events.owned")
  }

  @Test func `requests that don't belong to the sign-in are ignored`() async throws {
    let (credentials, _, shown) = try await signIn(browser: { page in
      let uri = try redirectURI(of: page)
      let others = [
        "/favicon.ico", "/", "/?code=stolen", "/?code=stolen&state=guessed",
        "/?error=access_denied",
      ].compactMap { URL(string: "\(uri)\($0)") }
      return try others + accept(page) + others
    })
    #expect(credentials == SimulatedGoogle.credentials)
    let ignored = ["", "", "", "", ""]
    #expect(shown == ignored + ["You can close this window and go back to the terminal."] + ignored)
  }

  @Test func `a long answer from Google is read to its end`() async throws {
    let credentials = try await signIn(browser: { page in
      let answer = try SimulatedGoogle.redirect(from: page).absoluteString
      let long = answer.replacing("?", with: "?" + String(repeating: "long&", count: 5_000))
      return [try #require(URL(string: long))]
    }).credentials
    #expect(credentials == SimulatedGoogle.credentials)
  }

  @Test func `a request that never ends doesn't hold up the sign-in`() async throws {
    let session = URLSession(configuration: .ephemeral)
    defer { session.invalidateAndCancel() }
    let credentials = try await signIn(browser: { page in
      let port = try #require(try redirectURI(of: page).port)
      let connection = session.streamTask(withHostName: "127.0.0.1", port: port)
      connection.resume()
      try await connection.write(Data("GET /".utf8), timeout: 10)
      return try accept(page)
    }).credentials
    #expect(credentials == SimulatedGoogle.credentials)
  }

  @Test func `the tool listens on 127.0.0.1 alone`() async throws {
    _ = try await signIn(browser: { page in
      let port = try #require(try redirectURI(of: page).port)
      let elsewhere = try #require(URL(string: "http://[::1]:\(port)"))
      await #expect(throws: URLError.self) {
        try await URLSession(configuration: .ephemeral).data(from: elsewhere)
      }
      return try accept(page)
    })
  }

  @Test func `every sign-in has a state and a PKCE challenge of its own`() async throws {
    var seen: Set<String> = []
    for _ in 1...3 {
      let query = URLRequest(url: try await signIn(browser: accept).page).query
      for name in ["state", "code_challenge"] {
        let value = try #require(query[name])
        #expect(value.count == 43)
        #expect(seen.insert(value).inserted)
      }
    }
  }

  @Test func `if the user declines, the tool says so`() async throws {
    let failure = Failure(reason: "The sign-in was refused in the browser: access_denied")
    await #expect(throws: failure) {
      try await signIn(browser: { page in
        let state = try #require(URLRequest(url: page).query["state"])
        let answer = "\(try redirectURI(of: page))/?error=access_denied&state=\(state)"
        return [try #require(URL(string: answer))]
      })
    }
  }

  @Test func `a sign-in that can't reach Google ends as offline`() async throws {
    await #expect(throws: Failure.offline) {
      let answers: SimulatedGoogle.Answers = [1: .failure(URLError(.notConnectedToInternet))]
      return try await signIn(answers: answers, browser: accept)
    }
  }
}
