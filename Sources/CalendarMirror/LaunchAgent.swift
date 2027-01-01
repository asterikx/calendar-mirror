import Darwin
import Foundation
import ServiceManagement

struct LaunchAgent {
  static let startInterval = 300
  static let log = URL.libraryDirectory.appending(path: "Logs/calendar-mirror.log")

  private static let label = App.calendarMirror.rawValue
  private static let domain = "gui/\(getuid())"
  private static let service = "\(domain)/\(label)"

  var file = URL.libraryDirectory.appending(path: "LaunchAgents/\(label).plist")
  var launchctl: (_ arguments: [String]) -> (status: Int32, message: String) = launchctl(_:)
  var statusForLegacyPlist: (_ file: URL) -> SMAppService.Status =
    SMAppService.statusForLegacyPlist(at:)
  var defaults = UserDefaults.standard

  func start() throws(Failure) {
    try stop()
    do {
      guard let program = Bundle.main.executablePath else { throw CocoaError(.fileNoSuchFile) }
      let propertyList: NSDictionary = [
        "AssociatedBundleIdentifiers": Self.label,
        "Label": Self.label,
        "ProgramArguments": [program, "background"],
        "StandardErrorPath": Self.log.path,
        "StandardOutPath": Self.log.path,
        "StartInterval": Self.startInterval,
      ]
      try FileManager.default.createDirectory(
        at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
      try propertyList.write(to: file)
    } catch {
      throw Failure(reason: "\(file.path) can't be written: \(error.localizedDescription)")
    }
    let (status, message) = launchctl(["bootstrap", Self.domain, file.path])
    guard status == 0 else {
      throw Failure(reason: "macOS doesn't start background runs: \(message)")
    }
    guard statusForLegacyPlist(file) != .requiresApproval else {
      _ = launchctl(["bootout", Self.service])
      throw Failure(
        reason: "Calendar Mirror is switched off in System Settings under General > Login Items & "
          + "Extensions. Switch it on there, then start background runs again.")
    }
  }

  func stop() throws(Failure) {
    let (status, message) = launchctl(["bootout", Self.service])
    guard status == 0 || status == ESRCH else {
      throw Failure(reason: "macOS doesn't stop background runs: \(message)")
    }
    do {
      try FileManager.default.removeItem(at: file)
    } catch CocoaError.fileNoSuchFile {
    } catch {
      throw Failure(reason: "\(file.path) can't be removed: \(error.localizedDescription)")
    }
    defaults.failedRuns = 0
    defaults.hasUnfinishedRun = false
  }
}

func launchctl(_ arguments: [String]) -> (status: Int32, message: String) {
  let process = Process()
  let pipe = Pipe()
  process.executableURL = URL(filePath: "/bin/launchctl")
  process.arguments = arguments
  process.standardError = pipe
  do {
    try process.run()
    let output = try pipe.fileHandleForReading.readToEnd() ?? Data()
    process.waitUntilExit()
    let message = String(decoding: output, as: UTF8.self).prefix { $0 != "\n" }
    return (process.terminationStatus, String(message))
  } catch {
    return (EXIT_FAILURE, error.localizedDescription)
  }
}
