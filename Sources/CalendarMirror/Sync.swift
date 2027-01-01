import CryptoKit
import Foundation

struct Sync {
  let settings: Settings
  let credentials: Credentials
  var apple = AppleCalendars()
  var google = Google()
  var timeZone = TimeZone.current
  var print: (String) -> Void = { Swift.print($0) }

  func plan(showsTitles: Bool, now: Date = .now) async throws(Failure) {
    let changes = try await changes(for: calendar(), now: now)
    let lines = changes.map { $0.line(showsTitle: showsTitles, in: timeZone) }
    for line in lines.sorted() { print(line) }
    print("Changes: \(lines.count)")
  }

  func run(now: Date = .now) async throws(Failure) {
    let calendar = try await calendar()
    try await apply(changes(for: calendar, now: now), to: calendar)
  }

  func start(_ launchAgent: LaunchAgent) throws(Failure) {
    try launchAgent.start()
    print("Background runs are on. Their log is \(LaunchAgent.log.path).")
  }

  func clear(stopping launchAgent: LaunchAgent) async throws(Failure) {
    try launchAgent.stop()
    print("Background runs are off. Switch them on again with \"calendar-mirror start\".")
    let calendar = try await calendar()
    try await apply(calendar.events().map(Change.delete), to: calendar)
  }

  private func calendar() async throws(Failure) -> GoogleCalendar {
    let accessToken = try await credentials.accessToken(from: google)
    return GoogleCalendar(id: settings.target.calendar, accessToken: accessToken, google: google)
  }

  private func changes(for calendar: GoogleCalendar, now: Date) async throws(Failure) -> [Change] {
    let events = try await calendar.events()
    let entries = try await apple.entries(for: settings.sources, now: now)
    let key = SymmetricKey(data: Data(credentials.client.clientSecret.utf8))
    return try settings.changes(from: events, to: entries, now: now, timeZone: timeZone, key: key)
  }

  private func apply(_ changes: [Change], to calendar: GoogleCalendar) async throws(Failure) {
    try await calendar.apply(
      changes: changes, didApply: { print($0.line(showsTitle: false, in: timeZone)) })
  }
}

extension Sync {
  init(settings file: URL = Settings.file, keychain: Keychain = Keychain()) throws(Failure) {
    let settings = try Settings(contentsOf: file)
    try lock(file.deletingLastPathComponent()) { warn("Waiting for another run to end.") }
    self.init(settings: settings, credentials: try keychain.credentials())
  }
}
