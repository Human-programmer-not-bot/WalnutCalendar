import EventKit
import Foundation

struct CalendarSource: Identifiable, Equatable {
    var id: String
    var name: String
    var writable: Bool
    var subscribed: Bool
}

struct CalendarPreferences: Codable, Equatable {
    var connected = false
    var visible: Set<String> = []
    var holidays: Set<String> = []
    var destination = ""

    mutating func setVisible(_ id: String, _ shown: Bool) {
        if shown && !holidays.contains(id) { visible.insert(id) }
        else {
            visible.remove(id)
            if destination == id { destination = "" }
        }
    }

    mutating func setHoliday(_ id: String, _ selected: Bool) {
        if selected {
            holidays.insert(id)
            setVisible(id, false)
        } else {
            holidays.remove(id)
        }
    }
}

extension CalendarPreferences {
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        connected = try values.decode(Bool.self, forKey: .connected)
        visible = try values.decode(Set<String>.self, forKey: .visible)
        destination = try values.decode(String.self, forKey: .destination)
        // Versions before multi-selection saved one calendar ID or an empty string.
        if let id = try? values.decode(String.self, forKey: .holidays) {
            holidays = id.isEmpty ? [] : [id]
        } else {
            holidays = try values.decodeIfPresent(Set<String>.self, forKey: .holidays) ?? []
        }
        visible.subtract(holidays)
        if !visible.contains(destination) { destination = "" }
    }
}

struct SystemOrigin: Equatable {
    let calendarID: String
    let calendarName: String
    let identifier: String
    let modified: Date?
    let allDay: Bool
    let editable: Bool
}

struct CalendarSnapshot: Equatable {
    var sources: [CalendarSource] = []
    var events: [Appointment] = []
    var holidays: [Date: [String]] = [:]

    // EventKit recreates objects on refresh. A recurring series may share one
    // identifier, so match individual occurrences by their start as well.
    private struct Occurrence: Hashable {
        let calendarID: String
        let identifier: String
        let start: Date

        init?(_ event: Appointment) {
            guard let origin = event.origin, !origin.identifier.isEmpty else { return nil }
            calendarID = origin.calendarID
            identifier = origin.identifier
            start = event.start
        }
    }

    mutating func reuseIDs(from previous: CalendarSnapshot) {
        var ids: [Occurrence: UUID] = [:]
        for event in previous.events {
            if let key = Occurrence(event) { ids[key] = event.id }
        }
        for index in events.indices {
            guard let key = Occurrence(events[index]), let id = ids.removeValue(forKey: key) else { continue }
            events[index].id = id
        }
    }

    mutating func include(_ event: Appointment, asHoliday: Bool, within range: DateInterval,
                          calendar: Calendar = .gregorian) {
        guard asHoliday else {
            events.append(event)
            return
        }
        var day = calendar.startOfDay(for: max(range.start, event.start))
        let end = min(range.end, event.end)
        while day < end {
            if !holidays[day, default: []].contains(event.title) {
                holidays[day, default: []].append(event.title)
            }
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
            day = calendar.startOfDay(for: next)
        }
    }
}

enum CalendarFailure: CalendarMessage {
    case needsConsent, denied, unavailable, changed
    var messageKey: String {
        switch self {
        case .needsConsent: return "error.consent"
        case .denied: return "error.denied"
        case .unavailable: return "error.unavailable"
        case .changed: return "error.changed"
        }
    }
}

protocol CalendarService: Sendable {
    func request() async throws -> Bool
    func load(_ preferences: CalendarPreferences, range: DateInterval) async throws -> CalendarSnapshot
    func save(_ draft: Appointment, to id: String) async throws
    func delete(_ event: Appointment) async throws
}

// EventKit objects stay on this actor. Only value snapshots reach the UI.
actor SystemCalendar: CalendarService {
    private lazy var store = EKEventStore()

    func request() async throws -> Bool {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess: return true
        case .notDetermined, .writeOnly: break
        default: throw CalendarFailure.denied
        }
        guard Bundle.main.object(forInfoDictionaryKey: "NSCalendarsFullAccessUsageDescription") != nil else {
            throw CalendarFailure.unavailable
        }
        return try await store.requestFullAccessToEvents()
    }

    private func checkAccess() throws {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess: return
        case .notDetermined, .writeOnly: throw CalendarFailure.needsConsent
        default: throw CalendarFailure.denied
        }
    }

    private func descriptor(_ calendar: EKCalendar) -> CalendarSource {
        let title = calendar.title
        let name = calendar.source.map { "\($0.title) · \(title)" } ?? title
        return CalendarSource(id: calendar.calendarIdentifier, name: name,
                              writable: calendar.allowsContentModifications && !calendar.isSubscribed,
                              subscribed: calendar.isSubscribed)
    }

    private func editable(_ event: EKEvent) -> Bool {
        descriptor(event.calendar).writable && !event.isAllDay && !event.hasRecurrenceRules &&
            !event.isDetached && !event.hasAttendees && event.organizer == nil
    }

    func load(_ preferences: CalendarPreferences, range: DateInterval) throws -> CalendarSnapshot {
        try checkAccess()
        let calendars = store.calendars(for: .event)
        var result = CalendarSnapshot(sources: calendars.map(descriptor).sorted {
            $0.name.localizedStandardCompare($1.name) == .orderedAscending
        })
        let requested = calendars.filter {
            preferences.visible.contains($0.calendarIdentifier) || preferences.holidays.contains($0.calendarIdentifier)
        }
        guard !requested.isEmpty else { return result }
        let predicate = store.predicateForEvents(withStart: range.start, end: range.end, calendars: requested)
        for item in store.events(matching: predicate) {
            guard item.status != .canceled, let calendar = item.calendar,
                  let start = item.startDate, let end = item.endDate else { continue }
            let source = descriptor(calendar)
            let origin = SystemOrigin(calendarID: source.id, calendarName: source.name,
                                      identifier: item.eventIdentifier ?? "", modified: item.lastModifiedDate,
                                      allDay: item.isAllDay, editable: editable(item) && item.eventIdentifier != nil)
            let event = Appointment(title: item.title ?? "", start: start,
                                    end: max(end, start.addingTimeInterval(1)),
                                    tag: source.subscribed ? .moss : .blue, notes: item.notes ?? "", origin: origin)
            result.include(event, asHoliday: preferences.holidays.contains(source.id), within: range)
        }
        return result
    }

    private func original(_ origin: SystemOrigin) throws -> EKEvent {
        guard origin.editable, let event = store.event(withIdentifier: origin.identifier),
              event.calendar?.calendarIdentifier == origin.calendarID, editable(event),
              event.lastModifiedDate == origin.modified else { throw CalendarFailure.changed }
        return event
    }

    func save(_ draft: Appointment, to id: String) throws {
        try checkAccess()
        guard let calendar = store.calendar(withIdentifier: id), descriptor(calendar).writable else {
            throw CalendarFailure.unavailable
        }
        let event: EKEvent
        if let origin = draft.origin {
            guard origin.calendarID == id else { throw CalendarFailure.unavailable }
            event = try original(origin)
        } else {
            event = EKEvent(eventStore: store)
            event.calendar = calendar
        }
        event.title = draft.title
        event.startDate = draft.start
        event.endDate = draft.end
        event.notes = draft.notes
        try store.save(event, span: .thisEvent, commit: true)
    }

    func delete(_ event: Appointment) throws {
        try checkAccess()
        guard let origin = event.origin else { throw CalendarFailure.unavailable }
        try store.remove(try original(origin), span: .thisEvent, commit: true)
    }
}
