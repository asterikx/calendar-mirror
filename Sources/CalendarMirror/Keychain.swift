import Foundation
import Security

struct Keychain {
  var service = App.calendarMirror.rawValue

  func credentials() throws(Failure) -> Credentials {
    var query = item
    query[kSecReturnData] = true
    var data: CFTypeRef?
    let status = unsafe SecItemCopyMatching(query as CFDictionary, &data)
    if status != errSecItemNotFound { try check(status) }
    guard
      let data = data as? Data,
      let credentials = try? JSONDecoder().decode(Credentials.self, from: data)
    else {
      throw Failure(
        reason: "You aren't signed in to Google. Sign in with \"calendar-mirror signin FILE\", "
          + "where FILE is the file of your Google client.")
    }
    return credentials
  }

  func save(_ credentials: Credentials) throws(Failure) {
    SecItemDelete(item as CFDictionary)
    var item = item
    item[kSecValueData] = try? JSONEncoder().encode(credentials)
    try check(SecItemAdd(item as CFDictionary, nil))
  }

  private var item: [CFString: Any] {
    [kSecClass: kSecClassGenericPassword, kSecAttrService: service]
  }

  private func check(_ status: OSStatus) throws(Failure) {
    guard status == errSecSuccess else {
      let message = SecCopyErrorMessageString(status, nil) as String? ?? "error \(status)"
      throw Failure(reason: "The keychain refused the item \"\(service)\": \(message)")
    }
  }
}
