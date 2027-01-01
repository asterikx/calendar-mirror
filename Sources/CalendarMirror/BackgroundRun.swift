import CoreFoundation
import Foundation

struct BackgroundRun {
  static let timeLimit: UInt32 = 300

  var defaults = UserDefaults.standard
  var timeZone = TimeZone.current
  var print: (String) -> Void = { Swift.print($0) }
  var notify: (_ reason: String) -> Void = showNotice(_:)

  func perform(_ makeSync: () throws(Failure) -> Sync) async {
    if defaults.hasUnfinishedRun {
      fail(
        "The last run was cut off: it crashed, took longer than \(Self.timeLimit / 60) minutes, "
          + "or the Mac was shut down.")
    }
    defaults.hasUnfinishedRun = true
    do throws(Failure) {
      var sync = try makeSync()
      sync.print = log
      try await sync.run()
      defaults.failedRuns = 0
    } catch {
      switch error {
      case .offline: log(error.reason)
      case .failed(let reason): fail(reason)
      }
    }
    defaults.hasUnfinishedRun = false
  }

  private func fail(_ reason: String) {
    log(reason)
    defaults.failedRuns += 1
    let runsPerDay = 86_400 / LaunchAgent.startInterval
    if defaults.failedRuns % runsPerDay == 3 { notify(reason) }
  }

  private func log(_ message: String) {
    let time = Date.ISO8601FormatStyle(dateTimeSeparator: .space, timeZone: timeZone)
    print("\(Date.now.formatted(time))\t\(message)")
  }
}

extension UserDefaults {
  var failedRuns: Int {
    get { integer(forKey: "failedRuns") }
    set { set(newValue, forKey: "failedRuns") }
  }

  var hasUnfinishedRun: Bool {
    get { bool(forKey: "hasUnfinishedRun") }
    set { set(newValue, forKey: "hasUnfinishedRun") }
  }
}

private func showNotice(_ reason: String) {
  CFUserNotificationDisplayNotice(
    0, kCFUserNotificationCautionAlertLevel, nil, nil, nil,
    "Calendar Mirror's background runs fail" as CFString,
    "\(reason)\n\nMore is in \(LaunchAgent.log.path)." as CFString, nil)
}
