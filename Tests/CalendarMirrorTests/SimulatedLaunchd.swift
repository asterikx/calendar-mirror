import Foundation
import ServiceManagement

@testable import CalendarMirror

final class SimulatedLaunchd {
  typealias Answer = (status: Int32, message: String)

  let file: URL
  let defaults: UserDefaults
  var answers: [String: Answer] = [:]
  var status = SMAppService.Status.notRegistered
  private var jobs: [String: NSDictionary] = [:]
  private let folder: TemporaryFolder

  init() throws {
    folder = try TemporaryFolder()
    file = folder.url.appending(path: "LaunchAgents/io.github.asterikx.calendar-mirror.plist")
    defaults = try folder.defaults()
  }

  var job: NSDictionary? { jobs["gui/\(getuid())/io.github.asterikx.calendar-mirror"] }

  var launchAgent: LaunchAgent {
    LaunchAgent(
      file: file, launchctl: { self.answers[$0[0]] ?? self.answer(to: $0) },
      statusForLegacyPlist: {
        FileManager.default.fileExists(atPath: $0.path) ? self.status : .notRegistered
      }, defaults: defaults)
  }

  private func answer(to arguments: [String]) -> Answer {
    switch (arguments[0], arguments[1]) {
    case ("bootstrap", let domain):
      guard
        let job = NSDictionary(contentsOf: URL(filePath: arguments[2])),
        let label = job["Label"] as? String, jobs["\(domain)/\(label)"] == nil
      else { return (EIO, "Bootstrap failed: 5: Input/output error") }
      jobs["\(domain)/\(label)"] = job
      return (0, "")
    case ("bootout", let service):
      guard jobs.removeValue(forKey: service) != nil else {
        return (ESRCH, "Boot-out failed: 3: No such process")
      }
      return (0, "")
    default:
      return (EXIT_FAILURE, "Unrecognized subcommand: \(arguments[0])")
    }
  }
}
