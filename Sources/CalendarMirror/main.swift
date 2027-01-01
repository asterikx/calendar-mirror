import Darwin
import Foundation

let arguments = Array(CommandLine.arguments.dropFirst())
if arguments.first == "disclaim" {
  do {
    try disclaim()
  } catch {
    warn("Calendar Mirror can't start with its own calendar permission: \(error)")
    exit(1)
  }
}
unsafe setlinebuf(stdout)
signal(SIGPIPE, SIG_IGN)
do throws(Failure) {
  switch try Command(arguments) {
  case .signin(let file):
    try await SignIn().run(client: file.map(OAuthClient.init(contentsOf:)))
    print("You're signed in to Google.")
  case .plan(let showsTitles):
    try await Sync().plan(showsTitles: showsTitles)
  case .run:
    try await Sync().run()
  case .start:
    try Sync().start(LaunchAgent())
  case .stop:
    try LaunchAgent().stop()
    print("Background runs are off.")
  case .clear:
    try await Sync().clear(stopping: LaunchAgent())
  case .background:
    alarm(BackgroundRun.timeLimit)
    await BackgroundRun().perform { () throws(Failure) in try Sync() }
  }
} catch {
  warn(error.reason)
  exit(1)
}
