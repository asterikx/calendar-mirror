import Foundation
import Testing

@testable import CalendarMirror

private let haircut = entry(location: "Salon Lea", notes: "Bring the photo")
private let dentist = entry(identifier: "dentist", title: "Dentist", startDate: ten)
private let trip = entry(
  calendar: "Family", identifier: "trip", title: "Trip", startDate: saturday,
  endDate: saturday + 86_399, isAllDay: true)

private let rateLimit = googleError(message: "Rate Limit Exceeded", domain: "usageLimits")

struct GoogleCalendarTests {
  private static let examples: [(entry: Entry, event: String)] = [
    (
      haircut,
      """
      {
        "summary": "Haircut", "location": "Salon Lea", "description": "Bring the photo",
        "start": { "dateTime": "2027-01-07T20:00:00Z" },
        "end": { "dateTime": "2027-01-07T21:00:00Z" },
        "transparency": "opaque", "eventLabelId": "\(label)", "visibility": "private",
        "reminders": { "useDefault": false },
        "extendedProperties": {
          "private": {
            "createdBy": "io.github.asterikx.calendar-mirror",
            "entryId": "BeOLOBYZRFKYPmw0Rxv+VqirZyjf+JaqOKq7qGrA7ss="
          }
        }
      }
      """
    ),
    (
      trip,
      """
      {
        "summary": "Away", "start": { "date": "2027-01-09" }, "end": { "date": "2027-01-10" },
        "transparency": "opaque", "eventLabelId": "\(label)", "visibility": "private",
        "reminders": { "useDefault": false },
        "extendedProperties": {
          "private": {
            "createdBy": "io.github.asterikx.calendar-mirror",
            "entryId": "M/0Ts+P67vmUSZ3bLMTrVJ6arYzRWgSflz9uW/OZ9aw="
          }
        }
      }
      """
    ),
  ]

  private let google = SimulatedGoogle()

  private var calendar: GoogleCalendar {
    GoogleCalendar(id: "primary", accessToken: "token", google: Google(load: google.answer))
  }

  private func changes(for entries: [Entry]) async throws -> [Change] {
    let settings = Settings(
      sources: [source("Private", .full), source("Family", .busy)], target: target(label: label),
      windowDays: 30)
    return try settings.changes(
      from: await calendar.events(), to: entries, now: nine, timeZone: auckland, key: key)
  }

  private func run(_ entries: Entry...) async throws {
    try await calendar.apply(changes: changes(for: entries))
  }

  @Test func `all copies are found, however many pages Google splits them into`() async throws {
    try google.add(SimulatedGoogle.standup)
    for _ in 1...5 { try google.add(Self.examples[0].event) }
    google.answers[1] = .success((200, #"{ "items": [], "nextPageToken": "0=" }"#))
    #expect(try await calendar.events().count == 5)
  }

  @Test(arguments: [
    (404, googleError(message: "Not Found"), "Not Found"), (500, "", "HTTP status 500"),
    (403, rateLimit, "Rate Limit Exceeded"),
  ])
  func `if Google refuses to list the copies, the run stops before any change, with its message`(
    status: Int, body: String, message: String
  ) async {
    google.answers[1] = .success((status, body))
    let failure = Failure(reason: "Google refused to list the copies in \"primary\": \(message)")
    await #expect(throws: failure) { try await run(haircut) }
    #expect(google.requests.count == 1)
  }

  @Test(arguments: [
    "", "<html>", "{}",
    """
    { "items": [{
      "id": "1", "start": { "date": "2027-01-08" }, "end": { "date": "2027-01-09" },
      "reminders": { "useDefault": true },
      "extendedProperties": { "private": { "createdBy": "another app", "entryId": "1" } }
    }] }
    """,
  ])
  func `if Google's list can't be read or holds an event the tool didn't make, the run stops`(
    body: String
  ) async throws {
    google.answers[1] = .success((200, body))
    let failure = try await #require(throws: Failure.self) { try await run(haircut) }
    #expect(failure.reason.hasPrefix("Google's list of the copies can't be read: "))
    #expect(google.requests.count == 1)
  }

  @Test(
    arguments: [1, 3],
    [
      URLError.notConnectedToInternet, .networkConnectionLost, .cannotFindHost,
      .cannotConnectToHost, .dnsLookupFailed, .timedOut,
    ])
  func `a run that can't reach Google ends as offline, before the first change or later`(
    request: Int, code: URLError.Code
  ) async {
    google.answers[request] = .failure(URLError(code))
    await #expect(throws: Failure.offline) { try await run(haircut, dentist) }
    #expect(google.requests.count == request)
  }

  @Test func `a connection that isn't secure doesn't count as offline`() async throws {
    google.answers[1] = .failure(URLError(.serverCertificateUntrusted))
    let failure = try await #require(throws: Failure.self) { try await run(haircut) }
    #expect(failure.reason.hasPrefix("The request to Google failed: "))
  }

  @Test(arguments: examples)
  func `Google gets a private event with the copy's details and nothing else`(
    entry: Entry, event: String
  ) async throws {
    try await run(entry)
    let sent = try #require(google.requests.last).json
    #expect(try sent as NSDictionary == json(event) as NSDictionary)
  }

  @Test func `if nothing changed since the last run, there's nothing to do`() async throws {
    try await run(haircut, dentist, trip)
    #expect(try google.events.count == 3)
    #expect(try await changes(for: [haircut, dentist, trip]) == [])
  }

  @Test func `a title and a place that are too long aren't sent again`() async throws {
    let text = String(repeating: "ä", count: 1_025)
    let talk = entry(title: text, location: text)
    try await run(talk)
    #expect(try await changes(for: [talk]) == [])
  }

  @Test func `a moved entry's copy moves every time, and a deleted one's is removed`() async throws
  {
    try await run(haircut, dentist)
    for moved in [entry(startDate: ten), entry(startDate: saturday)] {
      try await run(moved)
      #expect(try google.events.count == 1)
      #expect(try await calendar.events().map(\.copy) == [copy(of: moved, label: label)])
    }
  }

  @Test(arguments: [
    #"{ "summary": "" }"#, #"{ "summary": "Meeting" }"#, #"{ "location": null }"#,
    #"{ "location": "Office" }"#, #"{ "description": null }"#, #"{ "description": "Cancel" }"#,
    #"{ "start": { "dateTime": "2027-01-07T19:00:00Z" } }"#,
    #"{ "end": { "dateTime": "2027-01-07T22:00:00Z" } }"#,
    #"{ "start": { "date": "2027-01-08" }, "end": { "date": "2027-01-09" } }"#,
    #"{ "transparency": "transparent" }"#,
    #"{ "eventLabelId": null }"#, #"{ "eventLabelId": "own" }"#,
    #"{ "visibility": "default" }"#, #"{ "visibility": "public" }"#,
    #"{ "visibility": "confidential" }"#,
    #"{ "reminders": { "useDefault": true } }"#,
    #"{ "reminders": { "useDefault": false, "overrides": [{ "method": "popup" }] } }"#,
    #"{ "attendees": [{ "email": "guest@example.com" }] }"#,
    #"{ "attachments": [{ "fileUrl": "https://example.com/file" }] }"#,
    #"{ "conferenceData": { "conferenceId": "abc-defg-hij" } }"#,
    #"{ "recurrence": ["RRULE:FREQ=WEEKLY"] }"#,
  ])
  func `a copy that's visibly changed in Google is put right by the next run`(
    change: String
  ) async throws {
    try await run(haircut)
    let right = try google.events
    try google.patch("1", with: change)
    let changes = try await changes(for: [haircut])
    #expect(changes.count == 1)
    try await calendar.apply(changes: changes)
    #expect(try google.events == right)
  }

  @Test func `a copy that's made to repeat in Google never counts as over`() async throws {
    try await run(haircut, dentist)
    let change = #"""
      {
        "recurrence": ["RRULE:FREQ=WEEKLY"],
        "start": { "dateTime": "2027-01-07T19:00:00Z" },
        "end": { "dateTime": "2027-01-07T20:00:00Z" }
      }
      """#
    try google.patch("1", with: change)
    try await run(dentist)
    #expect(try await calendar.events().map(\.copy) == [copy(of: dentist, label: label)])
  }

  @Test func `without a label in the settings, one that a copy is given in Google is removed`()
    async throws
  {
    let wanted = [(copy: copy(of: haircut), calendar: "Private")]
    try await calendar.apply(changes: wanted.map(Change.insert))
    let right = try google.events
    try google.patch("1", with: #"{ "eventLabelId": "own" }"#)
    try await calendar.apply(
      changes: wanted.changes(from: await calendar.events(), now: nine, timeZone: auckland))
    #expect(try google.events == right)
  }

  @Test func `events that the tool didn't make are never touched`() async throws {
    try google.add(SimulatedGoogle.standup)
    let others = try google.events
    try await run(haircut, dentist)
    try await run(dentist)
    try await calendar.apply(changes: calendar.events().map(Change.delete))
    #expect(try google.events == others)
  }

  @Test func `nothing the tool does notifies anybody`() async throws {
    try await run(haircut, dentist)
    try await run(entry(startDate: ten))
    let changes = google.requests.filter { $0.httpMethod != "GET" }
    #expect(Set(changes.map(\.httpMethod)) == ["POST", "PUT", "DELETE"])
    #expect(changes.allSatisfy { $0.query["sendUpdates"] == "none" })
  }

  @Test func `the ID of the work calendar can contain any character`() async throws {
    let id = "a/b?c#d%20e@example.com"
    let google = SimulatedGoogle(calendarId: id)
    let calendar = GoogleCalendar(
      id: id, accessToken: "token", google: Google(load: google.answer))
    try await calendar.apply(changes: [.insert(copy(of: haircut), calendar: "Private")])
    #expect(try await calendar.events().map(\.copy) == [copy(of: haircut)])
  }

  @Test func `a copy to remove that's already gone counts as removed`() async throws {
    try await run(haircut)
    let event = try #require(try await calendar.events().first)
    google.delete(event.id)
    let changes = [Change.delete(event), .delete(Event(id: "unknown", copy: event.copy))]
    var applied: [Change] = []
    try await calendar.apply(changes: changes, didApply: { applied.append($0) })
    #expect(applied == changes)
  }

  @Test func `if Google refuses to remove a copy, the run fails with its message`() async throws {
    try await run(haircut)
    let changes = try await calendar.events().map(Change.delete)
    google.answers[google.requests.count + 1] = .success((403, googleError(message: "Forbidden")))
    let failure = Failure(reason: "Google refused 1 of 1 changes: Forbidden")
    await #expect(throws: failure) { try await calendar.apply(changes: changes) }
  }

  @Test(arguments: [400, 403, 404, 410, 500])
  func `if Google refuses a change, the others are made, and the run fails with its message`(
    status: Int
  ) async throws {
    google.answers[3] = .success((status, googleError(message: "Invalid start time.")))
    let failure = Failure(reason: "Google refused 1 of 3 changes: Invalid start time.")
    await #expect(throws: failure) { try await run(haircut, dentist, trip) }
    #expect(try google.events.count == 2)
  }

  @Test(arguments: [
    (429, rateLimit, "Rate Limit Exceeded"), (403, rateLimit, "Rate Limit Exceeded"),
    (429, "", "HTTP status 429"), (503, "<html>", "HTTP status 503"),
  ])
  func `if Google is overloaded or limits the rate, the run stops, and the next one carries on`(
    status: Int, body: String, message: String
  ) async throws {
    google.answers[3] = .success((status, body))
    let failure = Failure(reason: "Google is overloaded or limits the rate: \(message)")
    await #expect(throws: failure) { try await run(haircut, dentist, trip) }
    #expect(google.requests.count == 3)
    #expect(try google.events.count == 1)
    try await run(haircut, dentist, trip)
    #expect(try google.events.count == 3)
  }
}
