import EventKit
import Foundation
import Testing

@testable import CalendarMirror

struct PlanTests {
  private func copies(
    of entries: [Entry], sources: [Settings.Source] = [source("Private", .full)], now: Date = nine
  ) -> [Copy] {
    let settings = Settings(sources: sources, target: target(), windowDays: 30)
    return settings.copies(of: entries, now: now, timeZone: auckland, key: key).map(\.copy)
  }

  private func starts(ofCopiesFrom entries: [Entry]) -> [EventDateTime] {
    copies(of: entries, sources: [source("Private", .full), source("Family", .full)]).map(\.start)
  }

  @Test(arguments: [
    ("2027-01-08T08:00:00+13:00", 1), ("2027-01-08T09:59:59+13:00", 1),
    ("2027-01-08T10:00:00+13:00", 0),
  ])
  func `an entry counts until it's over`(now: String, count: Int) throws {
    let entry = entry(startDate: nine, endDate: ten)
    #expect(copies(of: [entry], now: try date(now)).count == count)
  }

  @Test(arguments: [("2027-01-10T23:59:59+13:00", 1), ("2027-01-11T00:00:00+13:00", 0)])
  func `an all-day entry counts until its last day is over`(now: String, count: Int) throws {
    let weekend = entry(
      startDate: try date("2027-01-09T00:00:00+13:00"),
      endDate: try date("2027-01-10T23:59:59+13:00"), isAllDay: true)
    #expect(copies(of: [weekend], now: try date(now)).count == count)
  }

  @Test(arguments: [
    ("2027-02-07T09:00:00+13:00", false, 1), ("2027-02-07T09:00:01+13:00", false, 0),
    ("2027-02-07T00:00:00+13:00", true, 1), ("2027-02-08T00:00:00+13:00", true, 0),
  ])
  func `an entry counts if it starts within the set number of days`(
    start: String, isAllDay: Bool, count: Int
  ) throws {
    let start = try date(start)
    let entry = entry(startDate: start, endDate: start + 86_399, isAllDay: isAllDay)
    #expect(copies(of: [entry], now: nine).count == count)
  }

  @Test(arguments: [
    (EKParticipantStatus.declined, 0), (nil, 1), (.accepted, 1), (.tentative, 1), (.pending, 1),
    (.unknown, 1), (.delegated, 1), (.completed, 1), (.inProcess, 1),
  ])
  func `a declined entry doesn't count, with any other answer it does`(
    participantStatus: EKParticipantStatus?, count: Int
  ) {
    #expect(copies(of: [entry(participantStatus: participantStatus)]).count == count)
  }

  @Test(arguments: [
    (EKEventStatus.canceled, 0), (.none, 1), (.confirmed, 1), (.tentative, 1),
  ])
  func `a canceled entry doesn't count, with any other status it does`(
    status: EKEventStatus, count: Int
  ) {
    #expect(copies(of: [entry(status: status)]).count == count)
  }

  @Test(arguments: [(Details.full, 1), (.busy, 0)])
  func `an entry marked Free counts in a full calendar, but not in a busy one`(
    details: Details, count: Int
  ) {
    let copies = copies(of: [entry(availability: .free)], sources: [source("Private", details)])
    #expect(copies.count == count)
  }

  @Test func `an entry of a calendar that isn't in the settings gets no copy`() {
    #expect(copies(of: [entry(calendar: "Sports")]).isEmpty)
  }

  @Test(arguments: [
    ([source("Private", .full), source("Family", .full)], "in Private"),
    ([source("Family", .full), source("Private", .full)], "in Family"),
    ([source("Private", .full), source("Family", .busy)], "Away"),
    ([source("Family", .busy), source("Private", .full)], "Away"),
  ])
  func `the same event in two calendars gets one copy, by the busy or else the first calendar`(
    sources: [Settings.Source], title: String
  ) {
    let entries = ["Family", "Private"].map { entry(calendar: $0, title: "in \($0)") }
    #expect(copies(of: entries, sources: sources).map(\.summary) == [title])
  }

  @Test(arguments: [
    entry(calendar: "Family", participantStatus: .declined),
    entry(calendar: "Family", status: .canceled), entry(calendar: "Family", availability: .free),
  ])
  func `a calendar in which the event doesn't count is passed over`(entryInFamily: Entry) {
    let copies = copies(
      of: [entryInFamily, entry(calendar: "Private")],
      sources: [source("Family", .busy), source("Private", .full)])
    #expect(copies.map(\.summary) == ["Haircut"])
  }

  @Test func `a single event is the same in two calendars, even if it's moved in one`() {
    let moved = entry(calendar: "Family", startDate: ten)
    #expect(starts(ofCopiesFrom: [entry(calendar: "Private"), moved]) == [.dateTime(nine)])
  }

  @Test func `each occurrence of a series gets one copy, whichever calendar has it`() {
    let first = entry(calendar: "Private", hasRecurrenceRules: true)
    let firstAgain = entry(calendar: "Family", hasRecurrenceRules: true)
    let second = entry(calendar: "Family", hasRecurrenceRules: true, startDate: ten)
    #expect(
      starts(ofCopiesFrom: [first, firstAgain, second]) == [.dateTime(nine), .dateTime(ten)])
  }

  @Test func `a moved occurrence of a series gets no second copy`() {
    let occurrence = entry(calendar: "Private", hasRecurrenceRules: true)
    let moved = entry(calendar: "Family", identifier: "haircut/RID=821044800", startDate: ten)
    #expect(starts(ofCopiesFrom: [occurrence, moved]) == [.dateTime(nine)])
  }

  @Test func `a moved all-day occurrence gets no second copy either`() throws {
    let occurrence = entry(
      calendar: "Private", hasRecurrenceRules: true, startDate: saturday,
      endDate: saturday + 86_399, isAllDay: true)
    let moved = entry(
      calendar: "Family", identifier: "haircut/RID=821145600", startDate: saturday + 86_400,
      endDate: saturday + 2 * 86_400 - 1, isAllDay: true)
    let expected = EventDateTime.date(try #require(Day(rawValue: "2027-01-09")))
    #expect(starts(ofCopiesFrom: [occurrence, moved]) == [expected])
  }

  @Test func `invitations to two single occurrences of a series get a copy each`() {
    let first = entry(calendar: "Private", identifier: "haircut/RID=821044800")
    let second = entry(calendar: "Family", identifier: "haircut/RID=821048400", startDate: ten)
    #expect(starts(ofCopiesFrom: [first, second]) == [.dateTime(nine), .dateTime(ten)])
  }

  @Test func `two occurrences in one calendar get a copy each, even with the same identifier`() {
    let first = entry(hasRecurrenceRules: true)
    let changed = entry(identifier: "haircut/RID=821044800", startDate: ten)
    #expect(starts(ofCopiesFrom: [first, changed]) == [.dateTime(nine), .dateTime(ten)])
  }

  @Test(arguments: [
    ("Pacific/Auckland", "2027-01-09T00:00:00+13:00"),
    ("Europe/Berlin", "2027-01-09T00:00:00+01:00"),
    ("America/Los_Angeles", "2027-01-09T00:00:00-08:00"),
  ])
  func `an all-day occurrence stays the same one wherever the Mac is`(
    timeZone: String, startDate: String
  ) throws {
    let entry = entry(hasRecurrenceRules: true, startDate: try date(startDate), isAllDay: true)
    let id = entry.id(in: try #require(TimeZone(identifier: timeZone)))
    #expect(id == "haircut/RID=821145600")
  }
}
