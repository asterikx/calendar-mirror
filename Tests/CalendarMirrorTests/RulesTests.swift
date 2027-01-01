import Foundation
import Testing

@testable import CalendarMirror

struct RulesTests {
  private static let over = copies(from: nine - 3600)
  private static let current = copies(from: nine) + copies(from: ten)

  private static func copies(from startDate: Date) -> [Copy] {
    ["haircut", "dentist"].map { copy(of: entry(identifier: $0, startDate: startDate)) }
  }

  private static func lists(of copies: [Copy], upTo length: Int) -> [[Copy]] {
    guard length > 0 else { return [[]] }
    return [[]] + lists(of: copies, upTo: length - 1).flatMap { list in copies.map { [$0] + list } }
  }

  private func changes(from events: [Event], to copies: [Copy]) -> [Change] {
    copies.map { ($0, "Private") }.changes(from: events, now: nine, timeZone: auckland)
  }

  private func apply(_ changes: some Sequence<Change>, to events: [Event]) -> [Event] {
    changes.reduce(into: events) { events, change in
      switch change {
      case .insert(let copy, _): events.append(Event(id: "\(UUID())", copy: copy))
      case .update(let event, _): events = events.map { $0.id == event.id ? event : $0 }
      case .delete(let event): events.removeAll { $0 == event }
      }
    }
  }

  @Test(arguments: lists(of: current, upTo: 2))
  func `both rules hold after a run, whatever Google had and wherever the last run broke off`(
    wanted: [Copy]
  ) throws {
    for existing in Self.lists(of: Self.over + Self.current, upTo: 3) {
      let before = events(with: existing)
      let brokenOff = changes(from: before, to: wanted)
      for count in 0...brokenOff.count {
        let between = apply(brokenOff.prefix(count), to: before)
        let after = apply(changes(from: between, to: wanted), to: between)
        for copy in Self.current {
          try #require(after.count { $0.copy == copy } == wanted.count { $0 == copy })
        }
        for event in before where Self.over.contains(event.copy) {
          let copy = try #require(after.first { $0.id == event.id }).copy
          let entry = event.copy.extendedProperties
          let current = before.count {
            Self.current.contains($0.copy) && $0.copy.extendedProperties == entry
          }
          let needed = wanted.filter { $0.extendedProperties == entry }
          try #require(copy == event.copy || needed.count > current && needed.contains(copy))
        }
        try #require(changes(from: after, to: wanted.reversed()) == [])
      }
    }
  }
}
