import EventKit
import Foundation

struct AppleCalendars {
  var store = EKEventStore()
  var timeout = Duration.seconds(60)

  func entries(for sources: [Settings.Source], now: Date) async throws(Failure) -> [Entry] {
    try await requestFullAccess()
    let predicate = store.predicateForEvents(
      withStart: Calendar.current.startOfDay(for: now), end: .distantFuture,
      calendars: try calendars(for: sources))
    return store.events(matching: predicate).map(Entry.init)
  }

  private func requestFullAccess() async throws(Failure) {
    let (answers, continuation) = AsyncStream<Bool>.makeStream()
    store.requestFullAccessToEvents { isGranted, _ in continuation.yield(isGranted) }
    Task { [timeout] in
      try? await Task.sleep(for: timeout)
      continuation.finish()
    }
    switch await answers.first(where: { _ in true }) {
    case true:
      return
    case false:
      throw Failure(
        reason: "Calendar Mirror can't read your calendars. "
          + "Allow full access in System Settings > Privacy & Security > Calendars.")
    case nil:
      throw Failure(
        reason: "macOS asked for access to your calendars, but nobody answered. "
          + "Run \"calendar-mirror plan\" and allow it.")
    }
  }

  private func calendars(for sources: [Settings.Source]) throws(Failure) -> [EKCalendar] {
    let iCloud = store.calendars(for: .event).filter {
      $0.source?.title == "iCloud" && !$0.isSubscribed
    }
    return try sources.map { source throws(Failure) in
      let matches = iCloud.filter { $0.title == source.calendar }
      switch matches.count {
      case 0:
        throw Failure(reason: "iCloud has no calendar called \"\(source.calendar)\".")
      case 1:
        return matches[0]
      default:
        throw Failure(
          reason: "iCloud has several calendars called \"\(source.calendar)\". Rename one of them.")
      }
    }
  }
}

extension Entry {
  fileprivate init(_ event: EKEvent) {
    self.init(
      calendar: event.calendar.title,
      calendarItemExternalIdentifier: event.calendarItemExternalIdentifier,
      hasRecurrenceRules: event.hasRecurrenceRules, title: event.title, location: event.location,
      notes: event.notes, url: event.url, startDate: event.startDate, endDate: event.endDate,
      isAllDay: event.isAllDay, availability: event.availability, status: event.status,
      participantStatus: event.attendees?.first(where: \.isCurrentUser)?.participantStatus)
  }
}
