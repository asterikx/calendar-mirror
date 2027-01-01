import CryptoKit
import EventKit
import Foundation

struct Copy: Hashable {
  let summary: String
  let location: String?
  let description: String?
  let start: EventDateTime
  let end: EventDateTime
  let transparency: Transparency
  let eventLabelId: String?
  let visibility: Visibility
  let reminders: Reminders
  let extendedProperties: ExtendedProperties
  let attendees: AddedInGoogle?
  let attachments: AddedInGoogle?
  let conferenceData: AddedInGoogle?
  let recurrence: AddedInGoogle?

  enum Transparency: String, Codable {
    case opaque, transparent
  }

  enum Visibility: String, Codable {
    case `default`, `public`, `private`, confidential
  }

  struct Reminders: Hashable, Codable {
    let useDefault: Bool
    let overrides: AddedInGoogle?
  }

  struct ExtendedProperties: Hashable, Codable {
    let `private`: Private

    struct Private: Hashable, Codable {
      let createdBy: App
      let entryId: String
    }
  }

  struct AddedInGoogle: Hashable, Codable {}
}

enum App: String, Codable {
  case calendarMirror = "io.github.asterikx.calendar-mirror"
}

enum EventDateTime: Hashable {
  case date(Day)
  case dateTime(Date)

  func isSameOrBefore(_ date: Date, in timeZone: TimeZone) -> Bool {
    switch self {
    case .date(let day): day.rawValue <= Day(date, in: timeZone).rawValue
    case .dateTime(let dateTime): dateTime <= date
    }
  }
}

struct Day: RawRepresentable, Hashable, Codable {
  let rawValue: String

  init(_ date: Date, in timeZone: TimeZone) {
    rawValue = date.formatted(Self.format(in: timeZone))
  }

  init?(rawValue: String) {
    let format = Self.format(in: .gmt)
    guard (try? format.parse(rawValue))?.formatted(format) == rawValue else { return nil }
    self.rawValue = rawValue
  }

  private static func format(in timeZone: TimeZone) -> Date.ISO8601FormatStyle {
    Date.ISO8601FormatStyle(timeZone: timeZone).year().month().day()
  }
}

extension Copy {
  init(
    of entry: Entry, details: Details, target: Settings.Target, timeZone: TimeZone,
    key: SymmetricKey
  ) {
    switch details {
    case .full:
      let googleMeetFrame = /-::~:~::[~:]+::~:~::-/
      let notes = entry.notes?.replacing(googleMeetFrame, with: "")
      let text = [notes, entry.url?.absoluteString].compactMap { $0?.trimmed }
        .joined(separator: "\n\n")
      summary = entry.title?.oneLine ?? target.title
      location = entry.location?.oneLine
      description = text.truncated(to: 8_000)
      transparency =
        switch entry.availability {
        case .free: .transparent
        case .busy, .tentative, .unavailable, .notSupported: .opaque
        @unknown default: .opaque
        }
    case .busy:
      summary = target.title
      location = nil
      description = nil
      transparency = .opaque
    }
    if entry.isAllDay {
      let noonAfter = entry.endDate + 12 * 60 * 60
      start = .date(Day(entry.startDate, in: timeZone))
      end = .date(Day(noonAfter, in: timeZone))
    } else {
      start = .dateTime(entry.startDate)
      end = .dateTime(entry.endDate)
    }
    eventLabelId = target.label
    visibility = .private
    reminders = Reminders(useDefault: false, overrides: nil)
    extendedProperties = ExtendedProperties(
      private: ExtendedProperties.Private(
        createdBy: .calendarMirror, entryId: key.fingerprint(of: entry.id(in: timeZone))))
    attendees = nil
    attachments = nil
    conferenceData = nil
    recurrence = nil
  }
}

extension Copy: Codable {
  init(from decoder: any Decoder) throws(any Error) {
    let event = try decoder.container(keyedBy: CodingKeys.self)
    summary = try event.decodeIfPresent(String.self, forKey: .summary) ?? ""
    location = try event.decodeIfPresent(String.self, forKey: .location)
    description = try event.decodeIfPresent(String.self, forKey: .description)
    start = try event.decode(EventDateTime.self, forKey: .start)
    end = try event.decode(EventDateTime.self, forKey: .end)
    transparency = try event.decodeIfPresent(Transparency.self, forKey: .transparency) ?? .opaque
    eventLabelId = try event.decodeIfPresent(String.self, forKey: .eventLabelId)
    visibility = try event.decodeIfPresent(Visibility.self, forKey: .visibility) ?? .default
    reminders = try event.decode(Reminders.self, forKey: .reminders)
    extendedProperties = try event.decode(ExtendedProperties.self, forKey: .extendedProperties)
    attendees = try event.decodeIfPresent(AddedInGoogle.self, forKey: .attendees)
    attachments = try event.decodeIfPresent(AddedInGoogle.self, forKey: .attachments)
    conferenceData = try event.decodeIfPresent(AddedInGoogle.self, forKey: .conferenceData)
    recurrence = try event.decodeIfPresent(AddedInGoogle.self, forKey: .recurrence)
  }
}

extension EventDateTime: Codable {
  private enum CodingKeys: CodingKey {
    case date, dateTime
  }

  init(from decoder: any Decoder) throws(any Error) {
    let time = try decoder.container(keyedBy: CodingKeys.self)
    if let date = try time.decodeIfPresent(Day.self, forKey: .date) {
      self = .date(date)
    } else {
      self = .dateTime(try time.decode(Date.self, forKey: .dateTime))
    }
  }

  func encode(to encoder: any Encoder) throws(any Error) {
    var time = encoder.container(keyedBy: CodingKeys.self)
    switch self {
    case .date(let date): try time.encode(date, forKey: .date)
    case .dateTime(let dateTime): try time.encode(dateTime, forKey: .dateTime)
    }
  }
}

extension SymmetricKey {
  fileprivate func fingerprint(of text: String) -> String {
    let code = HMAC<SHA256>.authenticationCode(for: Data(text.utf8), using: self)
    return Data(code).base64EncodedString()
  }
}

extension StringProtocol {
  fileprivate var trimmed: String? {
    let text = trimmingCharacters(in: .whitespacesAndNewlines)
    return text.isEmpty ? nil : text
  }

  fileprivate func truncated(to maxLength: Int) -> String? {
    var remaining = maxLength
    return prefix {
      remaining -= $0.utf16.count
      return remaining >= 0
    }.trimmed
  }

  var oneLine: String? {
    split(whereSeparator: \.isNewline).compactMap(\.trimmed).joined(separator: ", ")
      .truncated(to: 1_024)
  }
}
