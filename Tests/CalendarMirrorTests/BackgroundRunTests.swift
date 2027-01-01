import EventKit
import Foundation
import Testing

@testable import CalendarMirror

final class BackgroundRunTests {
  private let folder: TemporaryFolder
  private let defaults: UserDefaults
  private let apple = SimulatedApple()
  private let google = SimulatedGoogle()
  private let calendar: EKCalendar
  private var lines: [String] = []
  private var notices: [String] = []

  init() throws {
    folder = try TemporaryFolder()
    defaults = try folder.defaults()
    calendar = apple.addCalendar(title: "Private")
  }

  private var backgroundRun: BackgroundRun {
    BackgroundRun(
      defaults: defaults, timeZone: auckland, print: { self.lines.append($0) },
      notify: { self.notices.append($0) })
  }

  private var sync: Sync {
    Sync(
      settings: Settings(sources: [source("Private", .full)], target: target(), windowDays: 30),
      credentials: SimulatedGoogle.credentials,
      apple: AppleCalendars(store: apple, timeout: .zero), google: Google(load: google.answer))
  }

  private func fail(count: Int = 1, with failure: Failure = Failure(reason: "Refused.")) async {
    for _ in 1...count {
      await backgroundRun.perform { () throws(Failure) in throw failure }
    }
  }

  @Test func `a background run logs its changes with the time in front`() async throws {
    apple.addEvent(to: calendar, startDate: .now + 3600)
    let start = Date.now
    await backgroundRun.perform { sync }
    let line = try #require(lines.first).split(separator: "\t", maxSplits: 1)
    #expect(lines.count == 1)
    #expect(line[1].hasSuffix("\tnew\tPrivate"))
    #expect(line[0].wholeMatch(of: /\d{4}-\d\d-\d\d \d\d:\d\d:\d\d\+1[23]00/) != nil)
    let format = Date.ISO8601FormatStyle(dateTimeSeparator: .space, timeZone: auckland)
    let time = try Date(String(line[0]), strategy: format)
    #expect(start - 1 <= time && time <= .now)
  }

  @Test func `a background run without changes logs nothing`() async {
    await backgroundRun.perform { sync }
    #expect(lines.isEmpty)
  }

  @Test(arguments: [
    (Failure(reason: "Refused."), "Refused."),
    (.offline, "Google can't be reached. This Mac seems to be offline."),
  ])
  func `a background run that fails or is offline logs the reason`(
    failure: Failure, reason: String
  ) async {
    await fail(with: failure)
    #expect(lines.count == 1)
    #expect(lines.first?.hasSuffix("\t\(reason)") == true)
  }

  @Test func `three failed runs in a row bring a notice with the reason`() async {
    await fail(count: 2)
    #expect(notices.isEmpty)
    await fail(with: Failure(reason: "Sign in again."))
    #expect(notices == ["Sign in again."])
  }

  @Test func `the notice comes again after a day of failed runs`() async {
    await fail(count: 290)
    #expect(notices.count == 1)
    await fail()
    #expect(notices.count == 2)
  }

  @Test func `a successful run ends the row of failed ones`() async {
    await fail(count: 2)
    await backgroundRun.perform { sync }
    await fail(count: 2)
    #expect(notices.isEmpty)
    await fail()
    #expect(notices.count == 1)
  }

  @Test func `an offline run counts neither as failed nor as successful`() async {
    await fail(count: 2)
    await fail(count: 10, with: .offline)
    #expect(notices.isEmpty)
    await fail()
    #expect(notices.count == 1)
  }

  @Test func `a run that never came to its end counts as failed`() async {
    let reason =
      "The last run was cut off: it crashed, took longer than 5 minutes, "
      + "or the Mac was shut down."
    await fail(count: 2)
    await backgroundRun.perform {
      var sync = sync
      sync.google.load = { _ in
        await self.backgroundRun.perform { self.sync }
        throw URLError(.notConnectedToInternet)
      }
      return sync
    }
    #expect(notices == [reason])
    #expect(lines.contains { $0.hasSuffix("\t\(reason)") })
  }
}
