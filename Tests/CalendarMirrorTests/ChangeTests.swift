import EventKit
import Foundation
import Testing

@testable import CalendarMirror

struct ChangeTests {
  private static let other = entry(identifier: "dentist", participantStatus: .declined)

  private func changes(
    in events: [Event], for entries: [Entry], label: String? = nil, now: Date = nine
  ) throws -> [Change] {
    let settings = Settings(
      sources: [source("Private", .full)], target: target(label: label), windowDays: 30)
    return try settings.changes(from: events, to: entries, now: now, timeZone: auckland, key: key)
  }

  @Test func `if nothing changed, nothing is sent to Google`() throws {
    let entries = [
      entry(), entry(hasRecurrenceRules: true), entry(hasRecurrenceRules: true, startDate: ten),
      entry(identifier: "trip", startDate: saturday, endDate: saturday + 86_399, isAllDay: true),
    ]
    #expect(try changes(in: [], for: entries).count == 4)
    let events = events(with: entries.reversed().map { copy(of: $0) })
    #expect(try changes(in: events, for: entries) == [])
  }

  @Test(arguments: [
    (entry(), entry(startDate: ten)),
    (entry(hasRecurrenceRules: true), entry(identifier: "haircut/RID=821044800", startDate: ten)),
  ])
  func `a moved entry's copy moves, alone or as one occurrence of a series`(
    entry: Entry, moved: Entry
  ) throws {
    let event = Event(id: "1", copy: copy(of: entry))
    #expect(
      try changes(in: [event], for: [moved]) == [
        .update(Event(id: "1", copy: copy(of: moved)), calendar: "Private")
      ])
  }

  @Test func `if a whole series is moved, its copies are removed and added anew`() throws {
    let event = Event(id: "1", copy: copy(of: entry(hasRecurrenceRules: true)))
    let moved = entry(hasRecurrenceRules: true, startDate: ten)
    #expect(
      try changes(in: [event], for: [moved]) == [
        .insert(copy(of: moved), calendar: "Private"), .delete(event),
      ])
  }

  @Test(arguments: [ten - 1, ten])
  func `a running entry's copy is extended, even if the copy's old end has passed`(now: Date) throws
  {
    let event = Event(id: "1", copy: copy(of: entry()))
    let extended = entry(endDate: ten + 3600)
    #expect(
      try changes(in: [event], for: [extended], now: now)
        == [.update(Event(id: "1", copy: copy(of: extended)), calendar: "Private")])
  }

  @Test(arguments: [
    [other], [entry(participantStatus: .declined)], [entry(status: .canceled)],
    [entry(startDate: nine - 3600, endDate: nine)],
  ])
  func `a deleted, declined, canceled or past entry's copy is removed, unless the copy is over`(
    entries: [Entry]
  ) throws {
    let event = Event(id: "1", copy: copy(of: entry()))
    #expect(try changes(in: [event], for: entries, now: ten - 1) == [.delete(event)])
    #expect(try changes(in: [event], for: entries, now: ten) == [])
  }

  @Test func `an all-day entry's copy is over when its last day is`() throws {
    let trip = entry(startDate: saturday, endDate: saturday + 86_399, isAllDay: true)
    let event = Event(id: "1", copy: copy(of: trip))
    #expect(
      try changes(in: [event], for: [Self.other], now: saturday + 86_399) == [.delete(event)])
    #expect(try changes(in: [event], for: [Self.other], now: saturday + 86_400) == [])
  }

  @Test func `the copies of a calendar that's taken out of the settings go the same way`() throws {
    let entries = [entry(), entry(calendar: "Family", identifier: "dentist")]
    let events = events(with: entries.map { copy(of: $0) })
    #expect(try changes(in: events, for: entries, now: ten - 1) == [.delete(events[1])])
    #expect(try changes(in: events, for: entries, now: ten) == [])
  }

  @Test func `if a setting changes, the copies are updated, unless they're over`() throws {
    let past = entry(identifier: "dentist", startDate: nine - 3600, endDate: nine)
    let events = events(with: [copy(of: past), copy(of: entry())])
    let labeled = Event(id: "2", copy: copy(of: entry(), label: label))
    #expect(
      try changes(in: events, for: [past, entry()], label: label) == [
        .update(labeled, calendar: "Private")
      ])
  }

  @Test func `a copy that's deleted in Google is put right`() throws {
    #expect(
      try changes(in: [], for: [entry()]) == [
        .insert(copy(of: entry()), calendar: "Private")
      ])
  }

  @Test func `if an entry has two copies, one is removed`() throws {
    let events = events(with: [copy(of: entry()), copy(of: entry())])
    #expect(try changes(in: events, for: [entry()]) == [.delete(events[0])])
  }

  @Test func `a copy that's over stays as it is if its entry has another one`() throws {
    let over = copy(of: entry(startDate: nine - 3600, endDate: nine))
    let events = events(with: [over, copy(of: entry())])
    let right = Event(id: "2", copy: copy(of: entry(startDate: ten)))
    #expect(
      try changes(in: events, for: [entry(startDate: ten)]) == [
        .update(right, calendar: "Private")
      ])
  }

  @Test func `no entry at all stops the run, but only if there are copies to remove`() throws {
    let event = Event(id: "1", copy: copy(of: entry()))
    let reason =
      "Your calendars returned no entries, so nothing was changed. "
      + #"If they really are empty, remove all copies with "calendar-mirror clear"."#
    #expect(throws: Failure(reason: reason)) {
      try changes(in: [event], for: [], now: ten - 1)
    }
    #expect(try changes(in: [event], for: [], now: ten) == [])
    #expect(try changes(in: [], for: []) == [])
  }
}
