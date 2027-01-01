import Foundation

struct GoogleCalendar {
  let id: String
  let accessToken: String
  let google: Google

  func events() async throws(Failure) -> [Event] {
    var events: [Event] = []
    var query = [
      "maxResults": "2500",
      "privateExtendedProperty": "createdBy=\(App.calendarMirror.rawValue)",
    ]
    while true {
      let page =
        switch try await send(method: .get, query: query) {
        case .success(let data): try Page(data)
        case .refused(_, let message), .overloaded(let message):
          throw Failure(reason: "Google refused to list the copies in \"\(id)\": \(message)")
        }
      events += page.items.compactMap(\.event)
      guard let token = page.nextPageToken else { return events }
      query["pageToken"] = token
    }
  }

  func apply(changes: [Change], didApply: (Change) -> Void = { _ in }) async throws(Failure) {
    var refusals: [String] = []
    for change in changes {
      switch try await send(change) {
      case .success:
        didApply(change)
      case .refused(let status, let message):
        switch change {
        case .delete where [404, 410].contains(status): didApply(change)
        case .insert, .update, .delete: refusals.append(message)
        }
      case .overloaded(let message):
        throw Failure(reason: "Google is overloaded or limits the rate: \(message)")
      }
    }
    guard let message = refusals.first else { return }
    throw Failure(
      reason: "Google refused \(refusals.count) of \(changes.count) changes: \(message)")
  }

  private func send(_ change: Change) async throws(Failure) -> Google.Response {
    var query = ["sendUpdates": "none"]
    switch change {
    case .insert(let copy, _):
      query["eventLabelVersion"] = "1"
      return try await send(method: .post, query: query, body: copy)
    case .update(let event, _):
      query["eventLabelVersion"] = "1"
      query["conferenceDataVersion"] = "1"
      query["supportsAttachments"] = "true"
      return try await send(method: .put, eventId: event.id, query: query, body: event)
    case .delete(let event):
      return try await send(method: .delete, eventId: event.id, query: query)
    }
  }

  private func send(
    method: Google.Method, eventId: String? = nil, query: [String: String],
    body: (any Encodable)? = nil
  ) async throws(Failure) -> Google.Response {
    var url = URL(staticString: "https://www.googleapis.com/calendar/v3/calendars")
      .appending(components: id, "events")
    if let eventId { url.append(component: eventId) }
    url.append(queryItems: query.queryItems)
    return try await google.send(
      method: method, url: url, accessToken: accessToken, body: body.map(Google.Body.json))
  }
}

private struct Page: Decodable {
  let items: [Item]
  let nextPageToken: String?

  struct Item: Decodable {
    let event: Event?

    private enum CodingKeys: CodingKey {
      case recurringEventId
    }

    init(from decoder: any Decoder) throws(any Error) {
      let item = try decoder.container(keyedBy: CodingKeys.self)
      event = try item.contains(.recurringEventId) ? nil : Event(from: decoder)
    }
  }

  init(_ data: Data) throws(Failure) {
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    do {
      self = try decoder.decode(Page.self, from: data)
    } catch {
      throw Failure(reason: "Google's list of the copies can't be read: \(error)")
    }
  }
}

extension Event: Codable {
  private enum CodingKeys: CodingKey {
    case id, sequence
  }

  init(from decoder: any Decoder) throws(any Error) {
    let event = try decoder.container(keyedBy: CodingKeys.self)
    id = try event.decode(String.self, forKey: .id)
    sequence = try event.decodeIfPresent(Int.self, forKey: .sequence)
    copy = try Copy(from: decoder)
  }

  func encode(to encoder: any Encoder) throws(any Error) {
    try copy.encode(to: encoder)
    var event = encoder.container(keyedBy: CodingKeys.self)
    try event.encodeIfPresent(sequence, forKey: .sequence)
  }
}
