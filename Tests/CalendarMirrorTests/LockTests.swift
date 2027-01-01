import Foundation
import System
import Testing

@testable import CalendarMirror

@Suite(.timeLimit(.minutes(1)))
final class LockTests {
  private let temporary: TemporaryFolder
  private var folder: URL { temporary.url }

  init() throws {
    temporary = try TemporaryFolder()
  }

  private func lockElsewhere() throws -> FileDescriptor {
    try FileDescriptor.open(FilePath(folder.path), .readOnly, options: [.sharedLock, .nonBlocking])
  }

  @Test func `while one command runs, no other can start`() throws {
    try lock(folder) { Issue.record("There's nothing to wait for.") }
    #expect(throws: Errno.wouldBlock) { try lockElsewhere() }
  }

  @Test func `a command says that it waits for another one, and starts once that has ended`()
    async throws
  {
    let other = try lockElsewhere()
    let (states, continuation) = AsyncStream<String>.makeStream()
    Thread.detachNewThread { [folder] in
      try? lock(folder) { continuation.yield("waits") }
      continuation.yield("starts")
    }
    var iterator = states.makeAsyncIterator()
    try #require(await iterator.next() == "waits")
    try await Task.sleep(for: .milliseconds(100))
    try other.close()
    #expect(await iterator.next() == "starts")
    #expect(throws: Errno.wouldBlock) { try lockElsewhere() }
  }

  @Test func `a folder that can't be locked is named`() {
    let missing = folder.appending(path: "missing")
    let failure = Failure(reason: "\(missing.path) can't be locked: No such file or directory")
    #expect(throws: failure) { try lock(missing) {} }
  }

  @Test func `a command reads the settings and the sign-in, and locks the settings' folder`() throws
  {
    let file = folder.appending(path: "settings.json")
    let json = """
      {
        "sources": [{ "calendar": "Private", "details": "full" }],
        "target": { "calendar": "primary", "title": "Away" }, "windowDays": 30
      }
      """
    try Data(json.utf8).write(to: file)
    let temporary = TemporaryKeychain()
    try temporary.keychain.save(SimulatedGoogle.credentials)
    let sync = try Sync(settings: file, keychain: temporary.keychain)
    #expect(
      sync.settings
        == Settings(sources: [source("Private", .full)], target: target(), windowDays: 30))
    #expect(sync.credentials == SimulatedGoogle.credentials)
    #expect(throws: Errno.wouldBlock) { try lockElsewhere() }
  }
}
