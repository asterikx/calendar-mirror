import Foundation
import Network

struct Redirect {
  let uri: String
  let query: [String: String]

  static func receive(
    state: String, open: @escaping @Sendable (_ uri: String) -> Void
  ) async throws(Failure) -> Redirect {
    let (redirects, continuation) = AsyncThrowingStream<Redirect, any Error>.makeStream()
    do {
      let listener = try NetworkListener(
        using: .parameters { TCP() }.localEndpoint(.hostPort(host: .ipv4(.loopback), port: .any))
      ).onStateUpdate { listener, state in
        if case .ready = state, let uri = listener.uri { open(uri) }
      }
      Task {
        do {
          try await listener.run { connection in
            let query = try await connection.query()
            guard query["state"] == state, let uri = listener.uri else {
              try await connection.respond("404 Not Found", text: "")
              return
            }
            try await connection.respond(
              "200 OK", text: "You can close this window and go back to the terminal.")
            continuation.yield(Redirect(uri: uri, query: query))
          }
        } catch {
          continuation.finish(throwing: error)
        }
      }
      for try await redirect in redirects { return redirect }
      throw CancellationError()
    } catch {
      throw Failure(reason: "The sign-in can't use a local port: \(error.localizedDescription)")
    }
  }
}

extension NetworkListener {
  fileprivate var uri: String? { port.map { "http://127.0.0.1:\($0.rawValue)" } }
}

extension NetworkConnection<TCP> {
  fileprivate func query() async throws(any Error) -> [String: String] {
    var head = Data()
    while !head.contains(Data("\r\n\r\n".utf8)) {
      head += try await receive(atMost: 8192).content
    }
    let target = String(decoding: head, as: UTF8.self).split(separator: " ").dropFirst().first
    let items = target.flatMap { URLComponents(string: String($0))?.queryItems } ?? []
    return Dictionary(items.map { ($0.name, $0.value ?? "") }) { first, _ in first }
  }

  fileprivate func respond(_ status: String, text: String) async throws(any Error) {
    let head = "HTTP/1.1 \(status)\r\nContent-Type: text/plain\r\nConnection: close\r\n\r\n"
    try await send(Data((head + text).utf8), endOfStream: true)
  }
}
