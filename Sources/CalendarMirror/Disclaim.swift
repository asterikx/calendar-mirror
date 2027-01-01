import Darwin
import Darwin.crt_externs
import Foundation
import System

func disclaim() throws(Errno) -> Never {
  typealias SetDisclaim =
    @convention(c) (UnsafeMutablePointer<posix_spawnattr_t?>, Int32) -> Int32
  guard let symbol = unsafe dlsym(dlopen(nil, RTLD_NOW), "responsibility_spawnattrs_setdisclaim")
  else { throw .noFunction }
  let setDisclaim = unsafe unsafeBitCast(symbol, to: SetDisclaim.self)

  func check(_ error: Int32) throws(Errno) {
    guard error == 0 else { throw Errno(rawValue: error) }
  }
  var attributes: posix_spawnattr_t?
  try check(unsafe posix_spawnattr_init(&attributes))
  try check(unsafe posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_SETEXEC)))
  try check(unsafe setDisclaim(&attributes, 1))

  guard let path = Bundle.main.executablePath else { throw .noSuchFileOrDirectory }
  let withoutDisclaim = unsafe CommandLine.unsafeArgv + 1
  unsafe withoutDisclaim[0] = CommandLine.unsafeArgv[0]
  let error = unsafe posix_spawn(
    nil, path, nil, &attributes, withoutDisclaim, _NSGetEnviron().pointee)
  throw Errno(rawValue: error)
}
