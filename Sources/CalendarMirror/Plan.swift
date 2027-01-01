import CryptoKit
import EventKit
import Foundation

extension Settings {
  func copies(
    of entries: [Entry], now: Date, timeZone: TimeZone, key: SymmetricKey
  ) -> [(copy: Copy, calendar: String)] {
    let limit = now + TimeInterval(windowDays * 24 * 60 * 60)
    let busyFirst = sources.sorted {
      switch ($0.details, $1.details) {
      case (.busy, .full): true
      case (.full, .busy), (.busy, .busy), (.full, .full): false
      }
    }
    var copies: [(copy: Copy, calendar: String)] = []
    for source in busyFirst {
      let copiedElsewhere = Set(copies.map(\.copy.extendedProperties.private.entryId))
      let freeCounts =
        switch source.details {
        case .full: true
        case .busy: false
        }
      for entry in entries where entry.calendar == source.calendar {
        let copy = Copy(
          of: entry, details: source.details, target: target, timeZone: timeZone, key: key)
        guard
          !copy.end.isSameOrBefore(now, in: timeZone),
          copy.start.isSameOrBefore(limit, in: timeZone),
          entry.participantStatus != .declined,
          entry.status != .canceled,
          entry.availability != .free || freeCounts,
          !copiedElsewhere.contains(copy.extendedProperties.private.entryId)
        else { continue }
        copies.append((copy, source.calendar))
      }
    }
    return copies
  }

  func changes(
    from events: [Event], to entries: [Entry], now: Date, timeZone: TimeZone, key: SymmetricKey
  ) throws(Failure) -> [Change] {
    let changes = copies(of: entries, now: now, timeZone: timeZone, key: key)
      .changes(from: events, now: now, timeZone: timeZone)
    if entries.isEmpty, !changes.isEmpty {
      throw Failure(
        reason: "Your calendars returned no entries, so nothing was changed. "
          + "If they really are empty, remove all copies with \"calendar-mirror clear\".")
    }
    return changes
  }
}

struct Event: Equatable {
  let id: String
  var sequence: Int?
  let copy: Copy
}

enum Change: Equatable {
  case insert(Copy, calendar: String)
  case update(Event, calendar: String)
  case delete(Event)
}

extension [(copy: Copy, calendar: String)] {
  func changes(from events: [Event], now: Date, timeZone: TimeZone) -> [Change] {
    var eventsByCopy = Dictionary(grouping: events, by: \.copy)
    let missing = filter { eventsByCopy[$0.copy]?.popLast() == nil }
    let others = eventsByCopy.values.joined()
    let isOver = { (event: Event) in
      event.copy.recurrence == nil && event.copy.end.isSameOrBefore(now, in: timeZone)
    }
    var over = Dictionary(
      grouping: others.filter(isOver), by: \.copy.extendedProperties.private.entryId)
    var current = Dictionary(
      grouping: others.filter { !isOver($0) }, by: \.copy.extendedProperties.private.entryId)
    let insertsAndUpdates = missing.map { copy, calendar in
      let entryId = copy.extendedProperties.private.entryId
      guard let other = current[entryId]?.popLast() ?? over[entryId]?.popLast()
      else { return Change.insert(copy, calendar: calendar) }
      let event = Event(id: other.id, sequence: other.sequence, copy: copy)
      return .update(event, calendar: calendar)
    }
    return insertsAndUpdates + current.values.joined().map(Change.delete)
  }
}

extension Change {
  func line(showsTitle: Bool, in timeZone: TimeZone) -> String {
    let (kind, copy, calendar) =
      switch self {
      case .insert(let copy, let calendar): ("new", copy, calendar)
      case .update(let event, let calendar): ("changed", event.copy, calendar)
      case .delete(let event): ("removed", event.copy, "")
      }
    let fields = copy.start.fields(in: timeZone) + [kind, calendar]
    let title = copy.summary.replacing(/\p{Cc}/, with: " ")
    return (showsTitle ? fields + [title] : fields).joined(separator: "\t")
  }
}

extension EventDateTime {
  fileprivate func fields(in timeZone: TimeZone) -> [String] {
    switch self {
    case .date(let day):
      return [day.rawValue, ""]
    case .dateTime(let dateTime):
      let time = Date.VerbatimFormatStyle(
        format:
          "\(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)):\(minute: .twoDigits)",
        timeZone: timeZone, calendar: .current)
      return [Day(dateTime, in: timeZone).rawValue, dateTime.formatted(time)]
    }
  }
}
