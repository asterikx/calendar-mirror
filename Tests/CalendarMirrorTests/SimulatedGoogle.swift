import CryptoKit
import Foundation
import Testing

@testable import CalendarMirror

final class SimulatedGoogle {
  typealias JSON = [String: Any]
  typealias Answers = [Int: Result<(status: Int, body: String), URLError>]

  var answers: Answers = [:]
  private(set) var requests: [URLRequest] = []
  private let calendarId: String
  private var saved: [String: JSON] = [:]
  private var deleted: Set<String> = []

  init(calendarId: String = "primary") {
    self.calendarId = calendarId
  }

  var events: [NSDictionary] {
    get throws {
      try list().map { event in
        event.filter { $0.key != "sequence" } as NSDictionary
      }
    }
  }

  func add(_ event: String) throws {
    insert(try json(event))
  }

  func patch(_ id: String, with change: String) throws {
    let event = try #require(saved[id]).merging(json(change)) { $1 }
    save(event.filter { !($0.value is NSNull) }, as: id)
  }

  func delete(_ id: String) {
    deleted.insert(id)
  }

  func answer(_ request: URLRequest) throws -> (Data, URLResponse) {
    requests.append(request)
    let (status, body) = try answers[requests.count]?.get() ?? answer(to: request)
    let response = HTTPURLResponse(
      url: try #require(request.url), statusCode: status, httpVersion: nil, headerFields: nil)
    return (Data(body.utf8), try #require(response))
  }

  private func answer(to request: URLRequest) throws -> (status: Int, body: String) {
    guard request.url?.absoluteString != "https://oauth2.googleapis.com/token" else {
      return try tokens(for: request)
    }
    guard request.value(forHTTPHeaderField: "Authorization") == "Bearer token" else {
      return (401, googleError(message: "Invalid Credentials"))
    }
    let path = try #require(request.url).path(percentEncoded: true).split(separator: "/")
      .compactMap(\.removingPercentEncoding)
    let collection = ["calendar", "v3", "calendars", calendarId, "events"]
    guard path.starts(with: collection) else {
      return (404, googleError(message: "Not Found"))
    }
    let contentType = request.value(forHTTPHeaderField: "Content-Type")
    guard request.httpBody == nil || contentType == "application/json" else {
      return (400, googleError(message: "This API does not support parsing form-encoded input."))
    }
    switch (request.httpMethod, path.dropFirst(collection.count).first) {
    case ("GET", nil):
      return (200, try text(page(for: request.query)))
    case ("POST", nil):
      insert(try event(in: request, replacing: [:]))
      return (200, "{}")
    case ("PUT", let id?):
      guard let old = saved[id] else {
        return (404, googleError(message: "Not Found"))
      }
      let event = try event(in: request, replacing: old)
      guard sequence(of: event) >= sequence(of: old) else {
        return (400, googleError(message: "Invalid sequence value."))
      }
      save(event, as: id)
      return (200, "{}")
    case ("DELETE", let id?):
      guard saved[id] != nil else {
        return (404, googleError(message: "Not Found"))
      }
      guard deleted.insert(id).inserted else {
        return (410, googleError(message: "Resource has been deleted"))
      }
      return (204, "")
    default:
      return (404, googleError(message: "Not Found"))
    }
  }

  private func insert(_ event: JSON) {
    saved["\(saved.count + 1)"] = event
  }

  private func save(_ event: JSON, as id: String) {
    saved[id] = event.merging(["sequence": sequence(of: event) + 1]) { $1 }
  }

  private func sequence(of event: JSON) -> Int {
    event["sequence"] as? Int ?? 0
  }

  private func event(in request: URLRequest, replacing old: JSON) throws -> JSON {
    var event = try request.json
    for field in ["summary", "location"] {
      event[field] = (event[field] as? String).flatMap { String($0.utf16.prefix(1_024)) }
    }
    if request.query["conferenceDataVersion"] != "1" {
      event["conferenceData"] = old["conferenceData"]
    }
    if request.query["supportsAttachments"] != "true" {
      event["attachments"] = old["attachments"]
    }
    if request.query["eventLabelVersion"] != "1" {
      event["eventLabelId"] = old["eventLabelId"]
    }
    return event
  }

  private func page(for query: [String: String]) throws -> JSON {
    let filter = try #require(query["privateExtendedProperty"])
    let events = try list().filter { event in
      let properties = event["extendedProperties"] as? [String: [String: String]]
      return properties?["private"]?.contains { "\($0)=\($1)" == filter } ?? false
    }
    .flatMap { withOccurrences($0, singleEvents: query["singleEvents"] == "true") }
    let start = query["pageToken"].flatMap { Int($0.dropLast()) } ?? 0
    let items = events.dropFirst(start).prefix(2)
    var page: JSON = ["items": Array(items)]
    if items.endIndex < events.count { page["nextPageToken"] = "\(items.endIndex)=" }
    return page
  }

  private func list() throws -> [JSON] {
    try saved.filter { !deleted.contains($0.key) }.sorted { $0.key < $1.key }.map { id, event in
      try shown(event: event, as: id)
    }
  }

  private func withOccurrences(_ event: JSON, singleEvents: Bool) -> [JSON] {
    guard event["recurrence"] != nil, let id = event["id"] else { return [event] }
    let occurrence: JSON = ["id": "\(id)_1", "recurringEventId": id, "summary": "Changed"]
    let changed = event.filter { $0.key != "recurrence" }.merging(occurrence) { $1 }
    if singleEvents { return [changed] }
    return [event, changed, ["id": "\(id)_2", "recurringEventId": id, "status": "cancelled"]]
  }

  private func shown(event: JSON, as id: String) throws -> JSON {
    var event = event
    event["id"] = id
    for (field, value) in ["summary": "", "transparency": "opaque", "visibility": "default"]
    where event[field] as? String == value {
      event[field] = nil
    }
    for field in ["start", "end"] {
      guard let time = (event[field] as? [String: String])?["dateTime"] else { continue }
      let format = Date.ISO8601FormatStyle(timeZoneSeparator: .colon, timeZone: auckland)
      let dateTime = try date(time).formatted(format)
      event[field] = ["dateTime": dateTime, "timeZone": auckland.identifier]
    }
    return event
  }
}

extension SimulatedGoogle {
  static let standup =
    #"{ "summary": "Standup", "start": { "date": "2027-01-08" }, "end": { "date": "2027-01-09" } }"#
  static let credentials = Credentials(client: client, refreshToken: "1//a+b&c=d e")
  static let client = OAuthClient(
    clientId: "1-a.apps.googleusercontent.com", clientSecret: "a+b/c&d=e f")

  static func redirect(from page: URL) throws -> URL {
    let query = URLRequest(url: page).query
    try #require(page.absoluteString.hasPrefix("https://accounts.google.com/o/oauth2/v2/auth?"))
    try #require(query["client_id"] == client.clientId)
    try #require(query["response_type"] == "code")
    try #require(query["code_challenge_method"] == "S256")
    let challenge = try #require(query["code_challenge"])
    let uri = try #require(query["redirect_uri"])
    return try #require(URL(string: uri)).appending(queryItems: [
      URLQueryItem(name: "code", value: code(challenge: challenge, redirectURI: uri)),
      URLQueryItem(name: "state", value: query["state"]),
    ])
  }

  private static func code(challenge: String, redirectURI: String) -> String {
    "4/\(challenge) \(redirectURI)"
  }

  private func tokens(for request: URLRequest) throws -> (status: Int, body: String) {
    let form = try request.form
    guard
      form["client_id"] == Self.client.clientId,
      form["client_secret"] == Self.client.clientSecret
    else { return (401, oauthError("invalid_client", "The OAuth client was not found.")) }
    let hash = SHA256.hash(data: Data(form["code_verifier", default: ""].utf8))
    let challenge = Data(hash)
      .base64EncodedString(options: [.base64URLAlphabet, .omitPaddingCharacter])
    let code = Self.code(challenge: challenge, redirectURI: form["redirect_uri", default: ""])
    let refreshToken = Self.credentials.refreshToken
    switch form["grant_type"] {
    case "authorization_code" where form["code"] == code:
      return (200, #"{ "access_token": "token", "refresh_token": "\#(refreshToken)" }"#)
    case "refresh_token" where form["refresh_token"] == refreshToken:
      return (200, #"{ "access_token": "token" }"#)
    default:
      return (400, oauthError("invalid_grant", "Bad Request"))
    }
  }
}

func oauthError(_ error: String, _ description: String) -> String {
  #"{ "error": "\#(error)", "error_description": "\#(description)" }"#
}

func googleError(message: String, domain: String = "global") -> String {
  #"{ "error": { "message": "\#(message)", "errors": [{ "domain": "\#(domain)" }] } }"#
}

func json(_ text: String) throws -> SimulatedGoogle.JSON {
  try #require(
    try JSONSerialization.jsonObject(with: Data(text.utf8)) as? SimulatedGoogle.JSON)
}

private func text(_ json: SimulatedGoogle.JSON) throws -> String {
  String(decoding: try JSONSerialization.data(withJSONObject: json), as: UTF8.self)
}

extension URLRequest {
  var query: [String: String] {
    let items = url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false)?.queryItems }
    return Dictionary(uniqueKeysWithValues: (items ?? []).map { ($0.name, $0.value ?? "") })
  }

  var form: [String: String] {
    get throws {
      try #require(httpMethod == "POST")
      try #require(value(forHTTPHeaderField: "Content-Type") == "application/x-www-form-urlencoded")
      var form = URLComponents()
      form.percentEncodedQuery = String(decoding: try #require(httpBody), as: UTF8.self)
        .replacing("+", with: "%20")
      let items = try #require(form.queryItems)
      return Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0.value ?? "") })
    }
  }

  var json: SimulatedGoogle.JSON {
    get throws {
      try CalendarMirrorTests.json(String(decoding: try #require(httpBody), as: UTF8.self))
    }
  }
}
