import Foundation
import System

func lock(_ folder: URL, waiting: () -> Void) throws(Failure) {
  let path = FilePath(folder.path)
  do {
    do {
      _ = try FileDescriptor.open(path, .readOnly, options: [.exclusiveLock, .nonBlocking])
    } catch Errno.wouldBlock {
      waiting()
      _ = try FileDescriptor.open(path, .readOnly, options: .exclusiveLock)
    }
  } catch {
    throw Failure(reason: "\(folder.path) can't be locked: \(error)")
  }
}
