import Foundation
import ServiceManagement
import Testing

@testable import CalendarMirror

final class LaunchAgentTests {
  private let launchd: SimulatedLaunchd

  init() throws {
    launchd = try SimulatedLaunchd()
  }

  @Test func `start has launchd start a background run every five minutes`() throws {
    try launchd.launchAgent.start()
    let job = try #require(launchd.job)
    #expect(job["StartInterval"] as? Int == 300)
    #expect(job["RunAtLoad"] == nil)
    let arguments = try #require(job["ProgramArguments"] as? [String])
    #expect(arguments[0] == Bundle.main.executablePath)
    #expect(try Command(Array(arguments.dropFirst())) == .background)
  }

  @Test func `the background job is a file in the user's LaunchAgents folder`() {
    let name = "Library/LaunchAgents/io.github.asterikx.calendar-mirror.plist"
    #expect(LaunchAgent().file == URL.homeDirectory.appending(path: name))
  }

  @Test func `background runs write everything into one log`() throws {
    try launchd.launchAgent.start()
    let log = URL.homeDirectory.appending(path: "Library/Logs/calendar-mirror.log").path
    #expect(launchd.job?["StandardOutPath"] as? String == log)
    #expect(launchd.job?["StandardErrorPath"] as? String == log)
  }

  @Test func `System Settings lists background runs under the app's name`() throws {
    try launchd.launchAgent.start()
    let info = URL(filePath: "../../App/Info.plist", relativeTo: URL(filePath: #filePath))
    let appID = try #require(NSDictionary(contentsOf: info)?["CFBundleIdentifier"] as? String)
    #expect(launchd.job?["AssociatedBundleIdentifiers"] as? String == appID)
  }

  @Test func `start also works if background runs are already on`() throws {
    try launchd.launchAgent.start()
    try launchd.launchAgent.start()
    #expect(launchd.job != nil)
  }

  @Test func `stop switches background runs off, also after the next login`() throws {
    try launchd.launchAgent.start()
    try launchd.launchAgent.stop()
    #expect(launchd.job == nil)
    #expect(!FileManager.default.fileExists(atPath: launchd.file.path))
    try launchd.launchAgent.stop()
  }

  @Test func `if macOS refuses background runs, start says so`() throws {
    launchd.answers["bootstrap"] = (EIO, "Bootstrap failed: 5: Input/output error")
    let failure = Failure(
      reason: "macOS doesn't start background runs: Bootstrap failed: 5: Input/output error")
    #expect(throws: failure) { try launchd.launchAgent.start() }
  }

  @Test func `if the app is off in System Settings, start only says where to switch it on`() throws
  {
    launchd.status = .requiresApproval
    let failure = Failure(
      reason: "Calendar Mirror is switched off in System Settings under General > "
        + "Login Items & Extensions. Switch it on there, then start background runs again.")
    #expect(throws: failure) { try launchd.launchAgent.start() }
    #expect(launchd.job == nil)
    #expect(FileManager.default.fileExists(atPath: launchd.file.path))
  }

  @Test func `if macOS doesn't stop background runs, stop says so`() throws {
    try launchd.launchAgent.start()
    launchd.answers["bootout"] = (EPERM, "Boot-out failed: 1: Operation not permitted")
    let failure = Failure(
      reason: "macOS doesn't stop background runs: Boot-out failed: 1: Operation not permitted")
    #expect(throws: failure) { try launchd.launchAgent.stop() }
    #expect(FileManager.default.fileExists(atPath: launchd.file.path))
  }

  @Test(arguments: [
    ("/usr/share/dict/words", "removed"), ("/usr/share/dict/calendar-mirror.plist", "written"),
  ])
  func `a job file that can't be removed or written is named`(path: String, problem: String) throws
  {
    var launchAgent = launchd.launchAgent
    launchAgent.file = URL(filePath: path)
    let failure = try #require(throws: Failure.self) { try launchAgent.start() }
    #expect(failure.reason.hasPrefix("\(path) can't be \(problem): "))
  }

  @Test func `macOS tells a job that isn't loaded from other failures`() {
    let answer = launchctl(["bootout", "gui/\(getuid())/\(UUID())"])
    #expect(answer == (ESRCH, "Boot-out failed: 3: No such process"))
  }

  @Test func `start begins to count failed runs anew`() throws {
    launchd.defaults.failedRuns = 2
    launchd.defaults.hasUnfinishedRun = true
    try launchd.launchAgent.start()
    #expect(launchd.defaults.failedRuns == 0)
    #expect(!launchd.defaults.hasUnfinishedRun)
  }
}
