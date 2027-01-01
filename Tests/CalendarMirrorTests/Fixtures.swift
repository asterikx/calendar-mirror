import CryptoKit
import EventKit
import Foundation
import Testing

@testable import CalendarMirror

let auckland = TimeZone(identifier: "Pacific/Auckland")!
let nine = Date(timeIntervalSince1970: 1_799_352_000)
let ten = Date(timeIntervalSince1970: 1_799_355_600)
let saturday = Date(timeIntervalSince1970: 1_799_406_000)
let key = SymmetricKey(data: Data("secret".utf8))
let label = "5f1c7a3e-9b2d-4e8f-a6c4-0d3b8e7f2a91"

func date(_ text: String) throws -> Date {
  try Date(text, strategy: .iso8601)
}

func source(_ calendar: String, _ details: Details) -> Settings.Source {
  Settings.Source(calendar: calendar, details: details)
}

func target(label: String? = nil) -> Settings.Target {
  Settings.Target(calendar: "primary", label: label, title: "Away")
}

func entry(
  calendar: String = "Private", identifier: String = "haircut", hasRecurrenceRules: Bool = false,
  title: String? = "Haircut", location: String? = nil, notes: String? = nil, url: String? = nil,
  startDate: Date = nine, endDate: Date? = nil, isAllDay: Bool = false,
  availability: EKEventAvailability = .busy, status: EKEventStatus = .none,
  participantStatus: EKParticipantStatus? = nil
) -> Entry {
  Entry(
    calendar: calendar, calendarItemExternalIdentifier: identifier,
    hasRecurrenceRules: hasRecurrenceRules, title: title, location: location, notes: notes,
    url: url.flatMap(URL.init(string:)), startDate: startDate,
    endDate: endDate ?? startDate + 3600, isAllDay: isAllDay, availability: availability,
    status: status, participantStatus: participantStatus)
}

func copy(
  of entry: Entry, details: Details = .full, label: String? = nil, timeZone: TimeZone = auckland
) -> Copy {
  Copy(of: entry, details: details, target: target(label: label), timeZone: timeZone, key: key)
}

final class TemporaryKeychain {
  let keychain = Keychain(service: "\(App.calendarMirror.rawValue).test.\(UUID())")

  deinit {
    let item = [kSecClass: kSecClassGenericPassword, kSecAttrService: keychain.service as CFString]
    SecItemDelete(item as CFDictionary)
  }
}

final class TemporaryFolder {
  let url = URL.temporaryDirectory.appending(path: "\(UUID())")

  init() throws {
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
  }

  deinit {
    try? FileManager.default.removeItem(at: url)
  }

  func defaults() throws -> UserDefaults {
    try #require(UserDefaults(suiteName: url.appending(path: "defaults").path))
  }
}

func events(with copies: [Copy]) -> [Event] {
  zip(1..., copies).map { Event(id: "\($0)", copy: $1) }
}
