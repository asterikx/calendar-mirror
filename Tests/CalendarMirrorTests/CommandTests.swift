import Foundation
import Testing

@testable import CalendarMirror

struct CommandTests {
  @Test(arguments: [
    (["signin", "/client.json"], Command.signin(client: URL(filePath: "/client.json"))),
    (["signin"], .signin(client: nil)), (["plan"], .plan(showsTitles: false)),
    (["plan", "--titles"], .plan(showsTitles: true)), (["run"], .run), (["start"], .start),
    (["stop"], .stop), (["clear"], .clear), (["background"], .background),
  ])
  func `every command is recognized with its options`(
    arguments: [String], command: Command
  ) throws {
    #expect(try Command(arguments) == command)
  }

  @Test(arguments: [
    [], ["help"], ["Run"], ["run", "--dry-run"], ["run", "plan"], ["plan", "--title"],
    ["plan", "titles"], ["plan", "--titles", "run"], ["clear", "2027"], ["--titles", "plan"],
    ["signin", "/client.json", "run"], ["signin", "--help"], ["start", "now"], ["stop", "start"],
    ["background", "run"],
  ])
  func `anything else is refused with a list of the commands`(arguments: [String]) throws {
    let reason = try #require(throws: Failure.self) { try Command(arguments) }.reason
    for command in ["signin [FILE]", "plan [--titles]", "run", "start", "stop", "clear"] {
      #expect(reason.contains("\n  \(command) "))
    }
  }
}
