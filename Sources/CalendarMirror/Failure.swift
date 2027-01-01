import Darwin

enum Failure: Error, Equatable {
  case offline
  case failed(String)

  init(reason: String) {
    self = .failed(reason)
  }

  var reason: String {
    switch self {
    case .offline: "Google can't be reached. This Mac seems to be offline."
    case .failed(let reason): reason
    }
  }
}

func warn(_ message: String) {
  unsafe fputs("\(message)\n", stderr)
}
