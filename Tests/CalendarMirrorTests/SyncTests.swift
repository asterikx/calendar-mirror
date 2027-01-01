import EventKit
import Foundation
import Testing

@testable import CalendarMirror

@Suite(.timeLimit(.minutes(1)))
final class SyncTests {
  private let apple = SimulatedApple()
  private let google = SimulatedGoogle(calendarId: "work")
  private let privateCalendar: EKCalendar
  private let familyCalendar: EKCalendar
  private var lines: [String] = []

  init() {
    privateCalendar = apple.addCalendar(title: "Private")
    familyCalendar = apple.addCalendar(title: "Family")
  }

  private func sync(in timeZone: TimeZone = auckland) -> Sync {
    let settings = Settings(
      sources: [source("Private", .full), source("Family", .busy)],
      target: Settings.Target(calendar: "work", label: nil, title: "Away"), windowDays: 30)
    return Sync(
      settings: settings, credentials: SimulatedGoogle.credentials,
      apple: AppleCalendars(store: apple, timeout: .zero), google: Google(load: google.answer),
      timeZone: timeZone, print: { self.lines.append($0) })
  }

  @Test func `plan lists by time what a run would do, and changes nothing`() async throws {
    let haircut = apple.addEvent(identifier: "haircut", to: privateCalendar)
    let dentist = apple.addEvent(identifier: "dentist", to: privateCalendar, startDate: ten)
    try await sync().run(now: nine)
    let copies = try google.events
    lines = []
    haircut.setValue(EKEventStatus.canceled.rawValue, forKey: "status")
    dentist.title = "Dentist"
    apple.addEvent(identifier: "trip", to: familyCalendar, startDate: nine + 1800)
    try await sync().plan(showsTitles: false, now: nine)
    #expect(
      lines == [
        "2027-01-08\t09:00\tremoved\t", "2027-01-08\t09:30\tnew\tFamily",
        "2027-01-08\t10:00\tchanged\tPrivate", "Changes: 3",
      ])
    #expect(try google.events == copies)
  }

  @Test func `a run does and lists what plan said, and the next one has nothing to do`()
    async throws
  {
    apple.addEvent(to: privateCalendar)
    try await sync().plan(showsTitles: false, now: nine)
    try await sync().run(now: nine)
    #expect(try google.events.count == 1)
    try await sync().run(now: nine)
    try await sync().plan(showsTitles: false, now: nine)
    let line = "2027-01-08\t09:00\tnew\tPrivate"
    #expect(lines == [line, "Changes: 1", line, "Changes: 0"])
  }

  @Test func `titles are listed if the user asks for them, places and notes never`() async throws {
    let haircut = apple.addEvent(identifier: "haircut", to: privateCalendar)
    haircut.location = "Salon Lea"
    haircut.notes = "Bring the photo"
    apple.addEvent(identifier: "trip", to: familyCalendar, startDate: ten)
    try await sync().plan(showsTitles: true, now: nine)
    #expect(
      lines == [
        "2027-01-08\t09:00\tnew\tPrivate\tHaircut", "2027-01-08\t10:00\tnew\tFamily\tAway",
        "Changes: 2",
      ])
  }

  @Test func `tabs and other control characters in a title are shown as spaces`() async throws {
    apple.addEvent(to: privateCalendar).title = "Hair\t\u{9B}cut"
    try await sync().plan(showsTitles: true, now: nine)
    #expect(lines == ["2027-01-08\t09:00\tnew\tPrivate\tHair  cut", "Changes: 1"])
  }

  @Test func `an all-day entry is listed first on its day, without a time`() async throws {
    let localNine = try #require(
      Calendar(identifier: .gregorian).date(
        from: DateComponents(year: 2027, month: 1, day: 8, hour: 9)))
    apple.addEvent(identifier: "haircut", to: privateCalendar, startDate: localNine)
    apple.addEvent(identifier: "trip", to: privateCalendar, startDate: localNine, isAllDay: true)
    try await sync(in: .current).plan(showsTitles: false, now: localNine)
    #expect(
      lines == [
        "2027-01-08\t\tnew\tPrivate", "2027-01-08\t09:00\tnew\tPrivate", "Changes: 2",
      ])
  }

  @Test func `a run that's refused or breaks off lists only the changes that Google made`()
    async throws
  {
    apple.addEvent(identifier: "haircut", to: privateCalendar, startDate: nine)
    apple.addEvent(identifier: "dinner", to: privateCalendar, startDate: nine + 12 * 3600)
    apple.addEvent(identifier: "trip", to: privateCalendar, startDate: saturday)
    google.answers[3] = .success((400, googleError(message: "Invalid start time.")))
    google.answers[5] = .failure(URLError(.networkConnectionLost))
    await #expect(throws: Failure.offline) { try await sync().run(now: nine) }
    #expect(lines == ["2027-01-08\t21:00\tnew\tPrivate"])
    lines = []
    try await sync().plan(showsTitles: false, now: nine)
    #expect(
      lines == [
        "2027-01-08\t09:00\tnew\tPrivate", "2027-01-09\t00:00\tnew\tPrivate", "Changes: 2",
      ])
  }

  @Test func `start switches background runs on, and says where their log is`() throws {
    let launchd = try SimulatedLaunchd()
    try sync().start(launchd.launchAgent)
    #expect(launchd.job != nil)
    let log = URL.homeDirectory.appending(path: "Library/Logs/calendar-mirror.log").path
    #expect(lines == ["Background runs are on. Their log is \(log)."])
  }

  @Test func `clear removes every copy, also one that's over, and nothing else`() async throws {
    try google.add(SimulatedGoogle.standup)
    let others = try google.events
    let lastYear = nine - 365 * 86_400
    apple.addEvent(identifier: "haircut", to: privateCalendar)
    apple.addEvent(identifier: "trip", to: familyCalendar, startDate: lastYear)
    try await sync().run(now: lastYear)
    try await sync().run(now: nine)
    try #require(try google.events.count == 3)
    lines = []
    apple.answer = false
    try await sync().clear(stopping: try SimulatedLaunchd().launchAgent)
    #expect(try google.events == others)
    #expect(
      lines.dropFirst().sorted() == [
        "2026-01-08\t09:00\tremoved\t", "2027-01-08\t09:00\tremoved\t",
      ])
  }

  @Test func `clear switches background runs off first, and says how to switch them on again`()
    async throws
  {
    let launchd = try SimulatedLaunchd()
    try launchd.launchAgent.start()
    google.answers[1] = .failure(URLError(.notConnectedToInternet))
    await #expect(throws: Failure.offline) {
      try await sync().clear(stopping: launchd.launchAgent)
    }
    #expect(launchd.job == nil)
    #expect(
      lines == ["Background runs are off. Switch them on again with \"calendar-mirror start\"."])
  }

  @Test func `an offline run ends without asking for access to the calendars`() async {
    google.answers[1] = .failure(URLError(.notConnectedToInternet))
    apple.answer = nil
    await #expect(throws: Failure.offline) { try await sync().run(now: nine) }
  }

  @Test func `the fingerprint in a copy is made with the Google client's secret`() async throws {
    apple.addEvent(identifier: "haircut", to: privateCalendar)
    try await sync().run(now: nine)
    let copy = try #require(google.requests.last).json
    let properties = copy["extendedProperties"] as? [String: [String: String]]
    #expect(
      properties?["private"]?["entryId"] == "XzdOXJT+nIvP6cZcqzQDtKZmfkwPcF7hECbW6jYf7Zk=")
  }
}
