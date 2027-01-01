import EventKit
import Foundation
import Testing

@testable import CalendarMirror

struct CopyTests {
  @Test func `a full copy has the title, the place, the notes and the link`() {
    let haircut = entry(
      location: "Salon Lea", notes: "Bring the photo", url: "https://example.com/salon")
    let copy = copy(of: haircut)
    #expect(copy.summary == "Haircut")
    #expect(copy.location == "Salon Lea")
    #expect(copy.description == "Bring the photo\n\nhttps://example.com/salon")
  }

  @Test func `nothing in a busy copy hints at the original`() {
    let haircut = entry(
      location: "Salon Lea", notes: "Bring the photo", url: "https://example.com/salon",
      availability: .free)
    let dentist = copy(of: entry(title: "Dentist"), details: .busy)
    let copy = copy(of: haircut, details: .busy)
    #expect(copy.summary == "Away")
    #expect(copy.location == nil)
    #expect(copy.description == nil)
    #expect(copy == dentist)
  }

  @Test(arguments: [nil, "", " \n"])
  func `an entry without a title gets the one from the settings`(title: String?) {
    #expect(copy(of: entry(title: title)).summary == "Away")
  }

  @Test(arguments: [
    ("Salon Lea\nMain Street 1\n\nCologne", "Salon Lea, Main Street 1, Cologne"),
    (" Salon Lea \r\n Cologne ", "Salon Lea, Cologne"),
    (" \n ", nil),
  ])
  func `title and place are on one line`(text: String, expected: String?) {
    let copy = copy(of: entry(title: text, location: text))
    #expect(copy.summary == expected ?? "Away")
    #expect(copy.location == expected)
  }

  @Test(arguments: [1_024, 1_025])
  func `title and place are cut to 1,024 characters`(length: Int) {
    let text = String(repeating: "ä", count: length)
    let copy = copy(of: entry(title: text, location: text))
    #expect(copy.summary == String(repeating: "ä", count: 1_024))
    #expect(copy.location == String(repeating: "ä", count: 1_024))
  }

  @Test(arguments: [
    ("Bring the photo", nil, "Bring the photo"),
    (nil, "https://example.com", "https://example.com"),
    ("", "https://example.com", "https://example.com"),
    ("\nFirst\n\nSecond\n", nil, "First\n\nSecond"),
    ("First\n\n", "https://example.com", "First\n\nhttps://example.com"),
    (" \n ", nil, nil),
    (nil, nil, nil),
  ])
  func `the description has what there is of notes and link`(
    notes: String?, url: String?, expected: String?
  ) {
    #expect(copy(of: entry(notes: notes, url: url)).description == expected)
  }

  @Test func `the two lines that frame Google Meet's block are left out`() {
    let frame = "-::~:~::~:~:~:~:~:~:~:~:~:~:~:~:~:~:~:~:~:~:~:~:~:~:~:~:~:~:~:~:~:~:~::~:~::-"
    let notes = "Agenda\n\(frame)\nJoin: https://meet.google.com/abc-defg-hij\n\(frame)"
    let expected = "Agenda\n\nJoin: https://meet.google.com/abc-defg-hij"
    #expect(copy(of: entry(notes: notes)).description == expected)
  }

  @Test(arguments: [(7_990, "\n\nhttps://"), (7_998, "")])
  func `the description is cut to 8,000 characters and never ends in an empty line`(
    length: Int, rest: String
  ) {
    let notes = String(repeating: "ä", count: length)
    let copy = copy(of: entry(notes: notes, url: "https://example.com"))
    #expect(copy.description == notes + rest)
  }

  @Test(arguments: [(7_998, "📅"), (7_999, "")])
  func `the 8,000 characters are counted in UTF-16`(length: Int, rest: String) {
    let notes = String(repeating: "ä", count: length)
    #expect(copy(of: entry(notes: notes + "📅")).description == notes + rest)
  }

  @Test(arguments: [(7_998, "🇩🇪"), (7_997, "👨‍👩‍👧‍👦"), (7_999, "e\u{301}")])
  func `the cut never splits a character`(length: Int, character: String) {
    let notes = String(repeating: "ä", count: length)
    #expect(copy(of: entry(notes: notes + character)).description == notes)
  }

  @Test(arguments: [
    (EKEventAvailability.free, Copy.Transparency.transparent), (.busy, .opaque),
    (.tentative, .opaque), (.unavailable, .opaque), (.notSupported, .opaque),
  ])
  func `a full copy of an entry marked Free stays Free, any other blocks the time`(
    availability: EKEventAvailability, transparency: Copy.Transparency
  ) {
    #expect(copy(of: entry(availability: availability)).transparency == transparency)
  }

  @Test(arguments: Details.allCases)
  func `a copy has the entry's start and end`(details: Details) {
    let copy = copy(of: entry(startDate: nine, endDate: ten), details: details)
    #expect(copy.start == .dateTime(nine))
    #expect(copy.end == .dateTime(ten))
  }

  @Test(arguments: [
    ("Europe/Berlin", "2027-01-08T00:00:00+01:00", "2027-01-08T23:59:59+01:00", "2027-01-09"),
    ("Europe/Berlin", "2027-01-08T00:00:00+01:00", "2027-01-10T23:59:59+01:00", "2027-01-11"),
    ("Pacific/Auckland", "2027-01-08T00:00:00+13:00", "2027-01-08T23:59:59+13:00", "2027-01-09"),
    ("Europe/Berlin", "2027-03-27T00:00:00+01:00", "2027-03-27T23:59:59+01:00", "2027-03-28"),
    ("Asia/Beirut", "2027-10-30T00:00:00+03:00", "2027-10-30T23:59:59+03:00", "2027-10-31"),
  ])
  func `an all-day entry stays one and ends the day after its last, also when clocks change`(
    timeZone: String, startDate: String, endDate: String, dayAfter: String
  ) throws {
    let entry = entry(startDate: try date(startDate), endDate: try date(endDate), isAllDay: true)
    let copy = copy(of: entry, timeZone: try #require(TimeZone(identifier: timeZone)))
    #expect(copy.start == .date(try #require(Day(rawValue: String(startDate.prefix(10))))))
    #expect(copy.end == .date(try #require(Day(rawValue: dayAfter))))
  }

  @Test(arguments: ["", "tomorrow", "2027-1-8", "2027-02-29", "2027-01-08T09:00:00Z"])
  func `an all-day date has to be a day that exists`(text: String) {
    #expect(Day(rawValue: text) == nil)
  }

  @Test(arguments: Details.allCases)
  func `every copy is private and has no reminders`(details: Details) {
    let copy = copy(of: entry(), details: details)
    #expect(copy.visibility == .private)
    #expect(copy.reminders == Copy.Reminders(useDefault: false, overrides: nil))
  }

  @Test(arguments: Details.allCases)
  func `every copy gets the label from the settings, or none`(details: Details) {
    #expect(copy(of: entry(), details: details, label: label).eventLabelId == label)
    #expect(copy(of: entry(), details: details).eventLabelId == nil)
  }

  @Test(arguments: [
    (entry(calendar: "Private"), "BeOLOBYZRFKYPmw0Rxv+VqirZyjf+JaqOKq7qGrA7ss="),
    (entry(calendar: "Family"), "BeOLOBYZRFKYPmw0Rxv+VqirZyjf+JaqOKq7qGrA7ss="),
    (entry(identifier: "dentist"), "NkLFXSDACn92Rwjdji0iSqTuma+Rx9u6dz3txTQJnFc="),
    (entry(hasRecurrenceRules: true), "yeNP9u/RyoWMQKTGwWUxcNJslmrJQ97fgi+o5zx2HLs="),
  ])
  func `a copy names its entry by a fingerprint made with the client's secret`(
    entry: Entry, entryId: String
  ) {
    #expect(copy(of: entry).extendedProperties.private.entryId == entryId)
    #expect(copy(of: entry, details: .busy).extendedProperties.private.entryId == entryId)
  }
}
