import EventKit
import Foundation

struct Entry: Equatable {
  let calendar: String
  let calendarItemExternalIdentifier: String
  let hasRecurrenceRules: Bool
  let title: String?
  let location: String?
  let notes: String?
  let url: URL?
  let startDate: Date
  let endDate: Date
  let isAllDay: Bool
  let availability: EKEventAvailability
  let status: EKEventStatus
  let participantStatus: EKParticipantStatus?

  func id(in timeZone: TimeZone) -> String {
    guard hasRecurrenceRules else { return calendarItemExternalIdentifier }
    let offset = isAllDay ? timeZone.secondsFromGMT(for: startDate) : 0
    let recurrenceID = Int(startDate.timeIntervalSinceReferenceDate) + offset
    return "\(calendarItemExternalIdentifier)/RID=\(recurrenceID)"
  }
}
