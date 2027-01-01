import Foundation

enum Command: Equatable {
  case signin(client: URL?)
  case plan(showsTitles: Bool)
  case run
  case start
  case stop
  case clear
  case background

  init(_ arguments: [String]) throws(Failure) {
    switch (arguments.first, Array(arguments.dropFirst())) {
    case ("signin", []): self = .signin(client: nil)
    case ("signin", let files) where files.count == 1 && !files[0].hasPrefix("-"):
      self = .signin(client: URL(filePath: files[0]))
    case ("plan", []): self = .plan(showsTitles: false)
    case ("plan", ["--titles"]): self = .plan(showsTitles: true)
    case ("run", []): self = .run
    case ("start", []): self = .start
    case ("stop", []): self = .stop
    case ("clear", []): self = .clear
    case ("background", []): self = .background
    default:
      throw Failure(
        reason: """
          Usage: calendar-mirror COMMAND

            signin [FILE]    sign in to Google; FILE is the file of your Google client
            plan [--titles]  see what a run would do, without changing anything
            run              bring the copies up to date
            start            switch background runs on
            stop             switch background runs off
            clear            remove every copy
          """)
    }
  }
}
