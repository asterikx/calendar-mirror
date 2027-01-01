import Foundation
import Testing

@testable import CalendarMirror

struct SettingsTests {
  private let file = URL.temporaryDirectory.appending(path: "\(UUID()).json")

  private func settings(_ json: String) throws -> Settings {
    try Data(json.utf8).write(to: file)
    defer { try? FileManager.default.removeItem(at: file) }
    return try Settings(contentsOf: file)
  }

  private func refusal(of json: String) throws -> String {
    try #require(throws: Failure.self) { try settings(json) }.reason
  }

  private func json(
    sources: String = #"[{ "calendar": "Private", "details": "full" }]"#,
    target: String = #"{ "calendar": "primary" }"#, others: String = ""
  ) -> String {
    #"{ "sources": \#(sources), "target": \#(target)\#(others) }"#
  }

  @Test func `the settings are in the .config folder`() {
    #expect(Settings.file.path == "\(NSHomeDirectory())/.config/calendar-mirror/settings.json")
  }

  @Test func `all settings are read, and the private calendars keep their order`() throws {
    let read = try settings(
      """
      {
        "sources": [
          { "calendar": "Private", "details": "full" },
          { "calendar": "Family", "details": "busy" }
        ],
        "target": { "calendar": "team@example.com", "label": "\(label)", "title": "Away" },
        "windowDays": 30
      }
      """)
    let expected = Settings(
      sources: [
        Settings.Source(calendar: "Private", details: .full),
        Settings.Source(calendar: "Family", details: .busy),
      ],
      target: Settings.Target(calendar: "team@example.com", label: label, title: "Away"),
      windowDays: 30)
    #expect(read == expected)
  }

  @Test(arguments: [
    (#"{ "calendar": "primary" }"#, ""),
    (
      #"{ "calendar": "primary", "label": null, "title": null }"#,
      #", "windowDays": null"#
    ),
  ])
  func `365 days, the title Busy and no label are the defaults`(
    target: String, others: String
  ) throws {
    let read = try settings(json(target: target, others: others))
    #expect(read.windowDays == 365)
    #expect(read.target.title == "Busy")
    #expect(read.target.label == nil)
  }

  @Test(arguments: [1, 1460])
  func `the days ahead to copy go up to four years`(days: Int) throws {
    #expect(try settings(json(others: #", "windowDays": \#(days)"#)).windowDays == days)
  }

  @Test(arguments: ["0", "1461", "-1", "1.5", #""30""#, "true"])
  func `any other number of days ahead is refused`(days: String) throws {
    let refusal = try refusal(of: json(others: #", "windowDays": \#(days)"#))
    #expect(refusal.hasSuffix(#": "windowDays" has to be a whole number from 1 to 1460."#))
  }

  @Test(arguments: ["[]", "null", #""Private""#, #"["Private"]"#, #"{ "Private": "full" }"#])
  func `at least one private calendar has to be listed`(sources: String) throws {
    let refusal = try refusal(of: json(sources: sources))
    let rule = #"a non-empty list of objects with "calendar" and "details", each calendar once"#
    #expect(refusal.hasSuffix(#": "sources" has to be \#(rule)."#))
  }

  @Test func `a private calendar is listed once`() throws {
    let sources = """
      [{ "calendar": "Private", "details": "full" }, { "calendar": "Private", "details": "busy" }]
      """
    let refusal = try refusal(of: json(sources: sources))
    #expect(refusal.hasSuffix(#"each calendar once."#))
  }

  @Test(arguments: [
    (#"[{ "calendar": "", "details": "full" }]"#, #"{ "calendar": "a" }"#, "sources.0.calendar"),
    (#"[{ "calendar": "a", "details": "full" }]"#, #"{ "calendar": "" }"#, "target.calendar"),
    (#"[{ "calendar": " ", "details": "full" }]"#, #"{ "calendar": "a" }"#, "sources.0.calendar"),
    (#"[{ "calendar": "a", "details": "full" }]"#, #"{ "calendar": " \n " }"#, "target.calendar"),
    (
      #"[{ "calendar": "a", "details": "full" }]"#, #"{ "calendar": "a", "title": "" }"#,
      "target.title"
    ),
    (
      #"[{ "calendar": "a", "details": "full" }]"#, #"{ "calendar": "a", "title": " \n " }"#,
      "target.title"
    ),
  ])
  func `a blank name or title is refused`(sources: String, target: String, setting: String) throws {
    let refusal = try refusal(of: json(sources: sources, target: target))
    #expect(refusal.contains(#": "\#(setting)" has to be "#))
  }

  @Test func `the title from the settings is on one line, without spaces around it`() throws {
    let target = #"{ "calendar": "primary", "title": " Away\nnow " }"#
    #expect(try settings(json(target: target)).target.title == "Away, now")
  }

  @Test(arguments: ["", #", "details": "some""#, #", "details": true"#])
  func `a private calendar is set to full or busy`(details: String) throws {
    let refusal = try refusal(of: json(sources: #"[{ "calendar": "Private"\#(details) }]"#))
    #expect(refusal.hasSuffix(#": "sources.0.details" has to be "full" or "busy"."#))
  }

  @Test func `a private calendar has a name, and the refusal says which one lacks it`() throws {
    let sources = #"[{ "calendar": "Private", "details": "full" }, { "details": "busy" }]"#
    let refusal = try refusal(of: json(sources: sources))
    #expect(refusal.hasSuffix(#": "sources.1.calendar" has to be the name of a calendar."#))
  }

  @Test(arguments: ["null", #""primary""#])
  func `the target is an object`(target: String) throws {
    let refusal = try refusal(of: json(target: target))
    #expect(refusal.hasSuffix(#": "target" has to be an object with "calendar"."#))
  }

  @Test(arguments: [
    "{}", #"{ "calendar": " primary" }"#, #"{ "calendar": "primary " }"#,
    #"{ "calendar": "primary\n" }"#,
  ])
  func `the work calendar has to be set, without spaces around it`(target: String) throws {
    let refusal = try refusal(of: json(target: target))
    let rule = #""primary" or the ID of a Google calendar, without spaces around it"#
    #expect(refusal.hasSuffix(#": "target.calendar" has to be \#(rule)."#))
  }

  @Test(arguments: ["Private", "", "3", " \(label)"])
  func `a label is set by its ID, not by its name`(text: String) throws {
    let refusal = try refusal(of: json(target: #"{ "calendar": "a", "label": "\#(text)" }"#))
    let rule = "the ID of a label in the Google calendar, not its name"
    #expect(refusal.hasSuffix(#": "target.label" has to be \#(rule)."#))
  }

  @Test func `a misspelled or misplaced setting is refused and named`() throws {
    let refusal = try refusal(of: json(others: #", "title": "Away""#))
    let known = "sources, target, windowDays"
    #expect(refusal.hasSuffix(#": "title" isn't a setting here, only \#(known)."#))
  }

  @Test func `a misspelled setting of a private calendar is refused and named`() throws {
    let sources = #"[{ "calendar": "Private", "detail": "busy" }]"#
    let refusal = try refusal(of: json(sources: sources))
    let known = "calendar, details"
    #expect(refusal.hasSuffix(#": "sources.0.detail" isn't a setting here, only \#(known)."#))
  }

  @Test func `a misspelled setting of the target is refused and named`() throws {
    let refusal = try refusal(of: json(target: #"{ "calendar": "primary", "labels": "a" }"#))
    let known = "calendar, label, title"
    #expect(refusal.hasSuffix(#": "target.labels" isn't a setting here, only \#(known)."#))
  }

  @Test func `a mistake in the JSON is refused, with its place`() throws {
    let refusal = try refusal(of: "{\n  \"windowDays\": 30\n  \"sources\": []\n}")
    #expect(refusal.contains("isn't valid JSON"))
    #expect(refusal.contains("line 3, column 3"))
  }

  @Test func `a mistake inside a text is refused as invalid JSON, with its place`() throws {
    let refusal = try refusal(of: "{\n  \"title\": \"a\tb\"\n}")
    #expect(refusal.contains("isn't valid JSON"))
    #expect(refusal.contains("line 2, column 14"))
  }

  @Test(arguments: ["[]", "null", "5", #""sources""#])
  func `a file that isn't an object is refused with what it has to be`(json: String) throws {
    let refusal = try refusal(of: json)
    #expect(refusal.hasSuffix(#" has to be an object with "sources" and "target"."#))
  }

  @Test(arguments: [
    (#""details": "full", "details": "busy""#, "", "sources.0.details"),
    (#""details": "some", "details": "busy""#, "", "sources.0.details"),
    (#""details": "full""#, #", "windowDays": 30, "windowDays": 30"#, "windowDays"),
  ])
  func `a setting written twice is refused and named`(
    details: String, others: String, setting: String
  ) throws {
    let sources = #"[{ "calendar": "Private", \#(details) }]"#
    let refusal = try refusal(of: json(sources: sources, others: others))
    #expect(refusal.hasSuffix(#": "\#(setting)" is written twice."#))
  }

  @Test(arguments: ["[]", "{", "{}"])
  func `a refusal names the file`(json: String) throws {
    #expect(try refusal(of: json).hasPrefix(file.path))
  }

  @Test func `a missing file is refused and named`() throws {
    let failure = try #require(throws: Failure.self) { try Settings(contentsOf: file) }
    #expect(failure.reason.hasPrefix("\(file.path) can't be read: "))
  }
}
