import Foundation
import Security
import Testing

@testable import CalendarMirror

struct KeychainTests {
  private let temporary = TemporaryKeychain()

  private func expectNoSignIn() {
    let failure = Failure(
      reason: "You aren't signed in to Google. Sign in with \"calendar-mirror signin FILE\", "
        + "where FILE is the file of your Google client.")
    #expect(throws: failure) { try temporary.keychain.credentials() }
  }

  @Test func `the keychain item is named after the app`() {
    #expect(Keychain().service == "io.github.asterikx.calendar-mirror")
  }

  @Test func `the keychain keeps the last sign-in`() throws {
    for refreshToken in ["old", "new"] {
      let credentials = Credentials(client: SimulatedGoogle.client, refreshToken: refreshToken)
      try temporary.keychain.save(credentials)
      #expect(try temporary.keychain.credentials() == credentials)
    }
  }

  @Test func `a new sign-in replaces the keychain item instead of updating it`() throws {
    let old: [CFString: Any] = [
      kSecClass: kSecClassGenericPassword, kSecAttrService: temporary.keychain.service,
      kSecAttrLabel: "old",
    ]
    #expect(SecItemAdd(old as CFDictionary, nil) == errSecSuccess)
    try temporary.keychain.save(SimulatedGoogle.credentials)
    #expect(SecItemCopyMatching(old as CFDictionary, nil) == errSecItemNotFound)
  }

  @Test func `without a saved sign-in, the tool says how to sign in`() {
    expectNoSignIn()
  }

  @Test func `a saved sign-in that can't be read counts as none`() {
    let item: [CFString: Any] = [
      kSecClass: kSecClassGenericPassword, kSecAttrService: temporary.keychain.service,
      kSecValueData: Data("{}".utf8),
    ]
    #expect(SecItemAdd(item as CFDictionary, nil) == errSecSuccess)
    expectNoSignIn()
  }
}
