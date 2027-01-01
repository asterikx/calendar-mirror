import EventKit
import Testing

@testable import CalendarMirror

@Suite(.timeLimit(.minutes(1)))
struct AppleCalendarsTests {
  private let apple = SimulatedApple()

  private func entries(
    for sources: [Settings.Source] = [source("Private", .full)], now: Date = nine
  ) async throws -> [Entry] {
    try await AppleCalendars(store: apple, timeout: .zero).entries(for: sources, now: now)
  }

  @Test func `an entry is read with everything that a copy needs`() async throws {
    let dinner = apple.addEvent(identifier: "dinner", to: apple.addCalendar(title: "Family"))
    dinner.title = "Dinner"
    dinner.location = "Trattoria"
    dinner.notes = "Bring the gift"
    dinner.url = URL(string: "https://example.com")
    dinner.addRecurrenceRule(EKRecurrenceRule(recurrenceWith: .weekly, interval: 1, end: nil))
    dinner.availability = .free
    dinner.setValue(EKEventStatus.tentative.rawValue, forKey: "status")
    let expected = entry(
      calendar: "Family", identifier: "dinner", hasRecurrenceRules: true, title: "Dinner",
      location: "Trattoria", notes: "Bring the gift", url: "https://example.com",
      availability: .free, status: .tentative)
    #expect(try await entries(for: [source("Family", .full)]) == [expected])
  }

  @Test func `the answer to an invitation is the user's own, not another guest's`() async throws {
    let calendar = apple.addCalendar(title: "Private")
    let guest = try #require(NSClassFromString("EKAttendee") as? NSObject.Type).init()
    guest.setValue(EKParticipantStatus.declined.rawValue, forKey: "participantStatus")
    apple.addEvent(to: calendar).setValue([guest], forKey: "attendees")
    let user = try #require(NSClassFromString("EKOrganizer") as? NSObject.Type).init()
    user.setValue(true, forKey: "currentUser")
    apple.addEvent(to: calendar).setValue([guest, user], forKey: "attendees")
    #expect(try await entries().map(\.participantStatus) == [nil, .accepted])
  }

  @Test(arguments: [
    ([], #"iCloud has no calendar called "Private"."#),
    (["Private", "family", "Family 2"], #"iCloud has no calendar called "Family"."#),
    (
      ["Family", "Private", "Family"],
      #"iCloud has several calendars called "Family". Rename one of them."#
    ),
  ])
  func `a calendar that doesn't exist, or whose name exists twice, stops the run and is named`(
    titles: [String], reason: String
  ) async {
    for title in titles { apple.addCalendar(title: title) }
    await #expect(throws: Failure(reason: reason)) {
      try await entries(for: [source("Private", .full), source("Family", .busy)])
    }
  }

  @Test func `only the private calendars named in the settings are read`() async throws {
    apple.addEvent(identifier: "haircut", to: apple.addCalendar(title: "Private"))
    apple.addEvent(identifier: "match", to: apple.addCalendar(title: "Sports"))
    apple.addCalendar(title: "Sports")
    #expect(try await entries().map(\.calendarItemExternalIdentifier) == ["haircut"])
  }

  @Test func `only calendars kept in iCloud are read, and no subscriptions`() async throws {
    apple.addEvent(identifier: "haircut", to: apple.addCalendar(title: "Private"))
    apple.addEvent(identifier: "trip", to: apple.addCalendar(title: "Family"))
    apple.addEvent(identifier: "standup", to: apple.addCalendar(title: "Private", account: "Work"))
    apple.addEvent(
      identifier: "birthday", to: apple.addCalendar(title: "Family", isSubscribed: true))
    let entries = try await entries(for: [source("Private", .full), source("Family", .busy)])
    #expect(entries.map(\.calendarItemExternalIdentifier) == ["haircut", "trip"])
  }

  @Test func `an all-day entry is found until its last day is over`() async throws {
    apple.addEvent(to: apple.addCalendar(title: "Private"), startDate: saturday, isAllDay: true)
    let start = Calendar.current.startOfDay(for: saturday)
    let expected = entry(startDate: start, endDate: start + 86_399, isAllDay: true)
    #expect(try await entries(now: start + 86_399.5) == [expected])
  }

  @Test func `the search reaches four years ahead, the longest window there is`() async throws {
    let lastSecond = nine + 1_460 * 86_400 - 1
    apple.addEvent(to: apple.addCalendar(title: "Private"), startDate: lastSecond)
    #expect(try await entries().map(\.startDate) == [lastSecond])
  }

  @Test(arguments: [
    (
      false,
      """
      Calendar Mirror can't read your calendars. \
      Allow full access in System Settings > Privacy & Security > Calendars.
      """
    ),
    (
      nil,
      """
      macOS asked for access to your calendars, but nobody answered. \
      Run "calendar-mirror plan" and allow it.
      """
    ),
  ])
  func `without access to the calendars, the run stops and says what to do`(
    answer: Bool?, reason: String
  ) async {
    apple.answer = answer
    await #expect(throws: Failure(reason: reason)) { try await entries() }
  }
}
