import EventKit

final class SimulatedApple: EKEventStore {
  var answer: Bool? = true
  private var isGranted = false
  private var calendars: [EKCalendar] = []
  private var events: [EKEvent] = []

  @discardableResult
  func addCalendar(
    title: String, account: String = "iCloud", isSubscribed: Bool = false
  ) -> EKCalendar {
    let source = EKSource()
    source.setValue(account, forKey: "title")
    let calendar = EKCalendar(for: .event, eventStore: self)
    calendar.title = title
    calendar.source = source
    calendar.setValue(isSubscribed, forKey: "subscribed")
    calendars.append(calendar)
    return calendar
  }

  @discardableResult
  func addEvent(
    identifier: String = "haircut", to calendar: EKCalendar, startDate: Date = nine,
    isAllDay: Bool = false
  ) -> EKEvent {
    setValue(true, forKey: "skipModificationValidation")
    let event = EKEvent(eventStore: self)
    event.setValue(identifier, forKey: "uniqueID")
    event.calendar = calendar
    event.title = "Haircut"
    event.startDate = startDate
    event.endDate = startDate + 3600
    event.isAllDay = isAllDay
    events.append(event)
    return event
  }

  override func requestFullAccessToEvents(
    completion: @escaping EKEventStoreRequestAccessCompletionHandler
  ) {
    guard let answer else { return }
    isGranted = answer
    completion(answer, nil)
  }

  override func calendars(for entityType: EKEntityType) -> [EKCalendar] {
    isGranted ? calendars : []
  }

  override func predicateForEvents(
    withStart startDate: Date, end endDate: Date, calendars: [EKCalendar]?
  ) -> NSPredicate {
    let end = min(endDate, startDate + 1_461 * 86_400)
    return NSPredicate { event, _ in
      guard let event = event as? EKEvent, calendars?.contains(event.calendar) ?? true
      else { return false }
      return event.startDate < end && event.endDate > startDate
    }
  }

  override func events(matching predicate: NSPredicate) -> [EKEvent] {
    events.filter(predicate.evaluate)
  }
}
