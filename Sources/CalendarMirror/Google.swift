import Foundation

struct Google {
  var load: (URLRequest) async throws(any Error) -> (Data, URLResponse) =
    URLSession(configuration: .ephemeral).data(for:)

  enum Method: String {
    case get = "GET"
    case post = "POST"
    case put = "PUT"
    case delete = "DELETE"
  }

  enum Body {
    case json(any Encodable)
    case form([String: String])
  }

  enum Response {
    case success(Data)
    case refused(Int, String)
    case overloaded(String)
  }

  func send(
    method: Method, url: URL, accessToken: String? = nil, body: Body? = nil
  ) async throws(Failure) -> Response {
    var request = URLRequest(url: url)
    request.httpMethod = method.rawValue
    if let accessToken {
      request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
    }
    do {
      switch body {
      case .json(let value):
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try encoder.encode(value)
      case .form(let fields):
        var form = URLComponents()
        form.queryItems = fields.queryItems
        let plusEscaped = form.percentEncodedQuery?.replacing("+", with: "%2B")
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = plusEscaped.map { Data($0.utf8) }
      case nil:
        break
      }
      let (data, response) = try await load(request)
      guard let response = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
      return Response(data, status: response.statusCode)
    } catch URLError.notConnectedToInternet, URLError.networkConnectionLost,
      URLError.cannotFindHost, URLError.cannotConnectToHost, URLError.dnsLookupFailed,
      URLError.timedOut
    {
      throw .offline
    } catch {
      throw Failure(reason: "The request to Google failed: \(error.localizedDescription)")
    }
  }
}

extension Google.Response {
  fileprivate init(_ data: Data, status: Int) {
    if (200..<300).contains(status) {
      self = .success(data)
      return
    }
    let calendarError = try? JSONDecoder().decode(CalendarError.self, from: data).error
    let oauthError = try? JSONDecoder.snakeCase.decode(OAuthError.self, from: data)
    let message = calendarError?.message ?? oauthError?.message ?? "HTTP status \(status)"
    let isLimit = calendarError?.errors?.contains { $0.domain == "usageLimits" } ?? false
    self =
      isLimit || [429, 503].contains(status) ? .overloaded(message) : .refused(status, message)
  }
}

private struct CalendarError: Decodable {
  let error: Details

  struct Details: Decodable {
    let message: String
    let errors: [Cause]?

    struct Cause: Decodable {
      let domain: String
    }
  }
}

private struct OAuthError: Decodable {
  let error: String
  let errorDescription: String?

  var message: String { [error, errorDescription].compactMap(\.self).joined(separator: ": ") }
}

extension JSONDecoder {
  static var snakeCase: JSONDecoder {
    let decoder = JSONDecoder()
    decoder.keyDecodingStrategy = .convertFromSnakeCase
    return decoder
  }
}

extension URL {
  init(staticString: StaticString) {
    guard let url = URL(string: "\(staticString)") else {
      preconditionFailure("\(staticString) isn't a URL")
    }
    self = url
  }
}

extension [String: String] {
  var queryItems: [URLQueryItem] { map { URLQueryItem(name: $0, value: $1) } }
}
