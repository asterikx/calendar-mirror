import Foundation
import Synchronization

struct Settings: Equatable {
  let sources: [Source]
  let target: Target
  let windowDays: Int

  struct Source: Equatable {
    let calendar: String
    let details: Details
  }

  struct Target: Equatable {
    let calendar: String
    let label: String?
    let title: String
  }
}

enum Details: String, CaseIterable, Decodable {
  case full, busy
}

extension Settings {
  static let file = URL.homeDirectory.appending(path: ".config/calendar-mirror/settings.json")

  init(contentsOf file: URL) throws(Failure) {
    let keys = Mutex([String]())
    let decoder = JSONDecoder()
    decoder.keyDecodingStrategy = .custom { path in
      keys.withLock { $0.append(path.map(name(of:)).joined(separator: ".")) }
      return path[path.count - 1]
    }
    do {
      let settings = Result { try decoder.decode(Settings.self, from: Data(contentsOf: file)) }
      var seen: Set<String> = []
      for key in keys.withLock({ $0 }) {
        guard seen.insert(key).inserted else {
          throw Failure(reason: "\"\(key)\" is written twice.")
        }
      }
      self = try settings.get()
    } catch let failure as Failure {
      throw Failure(reason: "\(file.path): \(failure.reason)")
    } catch DecodingError.dataCorrupted(let context) {
      let problem = (context.underlyingError as? CocoaError)?.userInfo[NSDebugDescriptionErrorKey]
      throw Failure(reason: "\(file.path) isn't valid JSON: \(problem ?? context.debugDescription)")
    } catch DecodingError.typeMismatch, DecodingError.valueNotFound {
      throw Failure(reason: "\(file.path) has to be an object with \"sources\" and \"target\".")
    } catch {
      throw Failure(reason: "\(file.path) can't be read: \(error.localizedDescription)")
    }
  }
}

extension Settings: Decodable {
  private enum CodingKeys: String, CodingKey, CaseIterable {
    case sources, target, windowDays
  }

  init(from decoder: any Decoder) throws(any Error) {
    let file = try SettingsObject<CodingKeys>(decoder)
    sources = try file.value(
      for: .sources,
      rule: "a non-empty list of objects with \"calendar\" and \"details\", each calendar once",
      allowed: { !$0.isEmpty && Set($0.map(\.calendar)).count == $0.count })
    target = try file.value(for: .target, rule: "an object with \"calendar\"")
    let eventKitLimit = 4 * 365
    windowDays =
      try file.valueIfPresent(
        for: .windowDays, rule: "a whole number from 1 to \(eventKitLimit)",
        allowed: (1...eventKitLimit).contains) ?? 365
  }
}

extension Settings.Source: Decodable {
  private enum CodingKeys: String, CodingKey, CaseIterable {
    case calendar, details
  }

  init(from decoder: any Decoder) throws(any Error) {
    let source = try SettingsObject<CodingKeys>(decoder)
    calendar = try source.value(
      for: .calendar, rule: "the name of a calendar", allowed: { $0.oneLine != nil })
    let rule = Details.allCases.map { "\"\($0.rawValue)\"" }.joined(separator: " or ")
    details = try source.value(for: .details, rule: rule)
  }
}

extension Settings.Target: Decodable {
  private enum CodingKeys: String, CodingKey, CaseIterable {
    case calendar, label, title
  }

  init(from decoder: any Decoder) throws(any Error) {
    let target = try SettingsObject<CodingKeys>(decoder)
    calendar = try target.value(
      for: .calendar,
      rule: "\"primary\" or the ID of a Google calendar, without spaces around it",
      allowed: { $0.oneLine == $0 })
    label = try target.valueIfPresent(
      for: .label, rule: "the ID of a label in the Google calendar, not its name",
      allowed: { UUID(uuidString: $0) != nil })
    let text: String? = try target.valueIfPresent(
      for: .title, rule: "a text that isn't blank", allowed: { $0.oneLine != nil })
    title = text?.oneLine ?? "Busy"
  }
}

private func name(of key: any CodingKey) -> String {
  key.intValue.map(String.init) ?? key.stringValue
}

private struct SettingsObject<Key: CodingKey & CaseIterable> {
  private struct ValidJSON: Decodable {
    init(from decoder: any Decoder) throws(any Error) {
      let value = try decoder.singleValueContainer()
      if value.decodeNil() { return }
      let kinds: [any Decodable.Type] = [
        Bool.self, Double.self, String.self, [ValidJSON].self, [String: ValidJSON].self,
      ]
      for kind in kinds {
        do {
          _ = try value.decode(kind)
          return
        } catch DecodingError.typeMismatch {}
      }
    }
  }

  private let values: KeyedDecodingContainer<Key>

  init(_ decoder: any Decoder) throws(any Error) {
    values = try decoder.container(keyedBy: Key.self)
    let keys = try decoder.singleValueContainer().decode([String: ValidJSON].self).keys
    for key in keys.sorted() where Key(stringValue: key) == nil {
      let known = Key.allCases.map(\.stringValue).joined(separator: ", ")
      throw Failure(reason: "\"\(path(to: key))\" isn't a setting here, only \(known).")
    }
  }

  func value<Value: Decodable>(
    for key: Key, rule: String, allowed: (Value) -> Bool = { _ in true }
  ) throws(Failure) -> Value {
    guard let value = try valueIfPresent(for: key, rule: rule, allowed: allowed) else {
      throw wrong(key, rule: rule)
    }
    return value
  }

  func valueIfPresent<Value: Decodable>(
    for key: Key, rule: String, allowed: (Value) -> Bool = { _ in true }
  ) throws(Failure) -> Value? {
    let value: Value?
    do {
      value = try values.decodeIfPresent(Value.self, forKey: key)
    } catch {
      throw error as? Failure ?? wrong(key, rule: rule)
    }
    if let value, !allowed(value) { throw wrong(key, rule: rule) }
    return value
  }

  private func wrong(_ key: Key, rule: String) -> Failure {
    Failure(reason: "\"\(path(to: key.stringValue))\" has to be \(rule).")
  }

  private func path(to key: String) -> String {
    (values.codingPath.map(name(of:)) + [key]).joined(separator: ".")
  }
}
