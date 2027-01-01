import Foundation
import Combine

// A month can be open without a selected day. This value also travels with a
// printed sheet so the curl and the live page use exactly the same selection.
struct CalendarPage: Hashable {
    let interval: DateInterval
    var month: Date { interval.start }
    let selected: Date?
    private let calendar: Calendar
    var identifier: Calendar.Identifier { calendar.identifier }
    var timeZone: TimeZone { calendar.timeZone }

    init(selecting date: Date, calendar: Calendar = .gregorian) {
        self.calendar = calendar
        interval = calendar.dateInterval(of: .month, for: date)!
        selected = calendar.startOfDay(for: date)
    }

    init(browsing date: Date, today: Date = Date(), calendar: Calendar = .gregorian) {
        self.calendar = calendar
        interval = calendar.dateInterval(of: .month, for: date)!
        selected = interval.start <= today && today < interval.end ? calendar.startOfDay(for: today) : nil
    }

    func moving(_ amount: Int, today: Date = Date()) -> Self {
        guard let next = calendar.date(byAdding: .month, value: amount, to: month) else { return self }
        return Self(browsing: next, today: today, calendar: calendar)
    }

    func marksToday(_ date: Date, today: Date) -> Bool {
        interval.start <= today && today < interval.end && calendar.isDate(date, inSameDayAs: today)
    }

    // Keep the selected civil day across travel. If the page was following
    // today, follow today's date at the destination instead.
    func changingZone(to destination: Calendar, previousToday: Date, now: Date) -> Self {
        if let selected, calendar.isDate(selected, inSameDayAs: previousToday) {
            return Self(selecting: now, calendar: destination)
        }
        var civil = Calendar.gregorian
        civil.timeZone = calendar.timeZone
        var parts = civil.dateComponents([.year, .month, .day], from: selected ?? month)
        parts.hour = 12
        civil.timeZone = destination.timeZone
        let day = civil.date(from: parts) ?? now
        return selected == nil ? Self(browsing: day, today: now, calendar: destination)
                               : Self(selecting: day, calendar: destination)
    }
}

struct Month {
    let calendar: Calendar
    let interval: DateInterval
    var start: Date { interval.start }
    let days: [Date]

    init(containing date: Date, calendar: Calendar = .gregorian) {
        self.calendar = calendar
        interval = calendar.dateInterval(of: .month, for: date)!
        let first = interval.start
        let offset = (calendar.component(.weekday, from: first) - calendar.firstWeekday + 7) % 7
        let count = calendar.range(of: .day, in: .month, for: first)!.count
        let rows = max(5, (offset + count + 6) / 7)
        days = (0..<(rows * 7)).map {
            // The first day can begin at 01:00 after a midnight DST transition.
            calendar.startOfDay(for: calendar.date(byAdding: .day, value: $0 - offset, to: first)!)
        }
    }

    func contains(_ date: Date) -> Bool {
        // A Japanese era can change mid-month without starting a new sheet.
        interval.start <= date && date < interval.end
    }
}

extension Calendar {
    static var gregorian: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .autoupdatingCurrent
        return calendar
    }
    func weekdayName(_ date: Date, locale: Locale = L10n.system.locale) -> String {
        date.formatted(Date.FormatStyle(locale: locale, calendar: self, timeZone: timeZone).weekday(.wide))
    }

    func clockTime(_ date: Date, locale: Locale = L10n.system.locale) -> String {
        date.formatted(Date.FormatStyle(locale: locale, calendar: self, timeZone: timeZone)
            .hour(.twoDigits(amPM: .abbreviated)).minute(.twoDigits))
    }
}

enum Tag: String, Codable, CaseIterable {
    // Keep the original raw values in events.json across language changes.
    case amber = "琥珀", moss = "苔绿", red = "朱红", blue = "湖蓝", plum = "梅紫"
}

struct InvalidAppointment: Error {}

struct Appointment: Identifiable, Codable, Equatable {
    var id = UUID()
    var title = ""
    var start: Date
    var end: Date
    var tag: Tag = .amber
    var notes = ""
    var origin: SystemOrigin? = nil

    // The legacy on-disk schema only represents this app's local appointments.
    enum CodingKeys: String, CodingKey { case id, title, start, end, tag, notes }


    static func draft(on date: Date, now: Date = Date(), calendar: Calendar = .gregorian) -> Self {
        let start: Date
        if calendar.isDate(date, inSameDayAs: now) {
            // The next hour can be tomorrow, including across a year or DST change.
            start = calendar.dateInterval(of: .hour, for: now)?.end ?? now.addingTimeInterval(3600)
        } else {
            start = calendar.date(bySettingHour: 9, minute: 0, second: 0, of: date) ?? date
        }
        return Self(start: start, end: start.addingTimeInterval(3600))
    }

    func displayTitle(in strings: L10n) -> String {
        title.isEmpty ? strings.text("event.untitled") : title
    }

    var valid: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && start < end
    }

    func overlaps(_ range: DateInterval) -> Bool {
        start < range.end && end > range.start
    }
}

struct Agenda {
    let events: [Appointment]

    func events(on date: Date, calendar: Calendar = .gregorian) -> [Appointment] {
        let interval = calendar.dateInterval(of: .day, for: date)!
        return events.filter { $0.overlaps(interval) }
    }

    // Limit expansion of multi-day events to the 35 or 42 visible cells.
    func byDay(in range: DateInterval, calendar: Calendar = .gregorian) -> [Date: [Appointment]] {
        var days: [Date: [Appointment]] = [:]
        for event in events where event.overlaps(range) {
            var day = calendar.startOfDay(for: max(event.start, range.start))
            let end = min(event.end, range.end)
            while day < end {
                days[day, default: []].append(event)
                guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
                day = calendar.startOfDay(for: next)
            }
        }
        return days
    }

    func matching(_ query: String, strings: L10n = .system) -> [Appointment] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        func matches(_ text: String) -> Bool {
            text.range(of: term, options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
                       locale: strings.locale) != nil
        }
        return events.filter {
            term.isEmpty || matches($0.displayTitle(in: strings)) || matches($0.notes)
        }
    }
}

@MainActor
final class CalendarModel: ObservableObject {
    private var local = Agenda(events: [])
    @Published private(set) var agenda = Agenda(events: [])
    @Published private(set) var system = CalendarSnapshot()
    @Published private(set) var preferences: CalendarPreferences
    @Published private(set) var refreshing = false
    @Published private var syncFailure: Error?
    var syncError: String? { syncFailure.map { strings.message(for: $0) } }
    var needsCalendarConsent: Bool { (syncFailure as? CalendarFailure) == .needsConsent }
    @Published var showSources = false
    @Published var showDisplaySettings = false
    private let service: any CalendarService
    private let defaults: UserDefaults?
    private static let sourceKey = "calendarSources.v1"
    private static let displayKey = "calendarDisplay.v1"
    private var revision = 0
    private var loadedRange: DateInterval?
    // Both calendar data and visible annotations affect the cached page images.
    private(set) var sheetRevision = 0
    @Published private(set) var page: CalendarPage
    @Published private(set) var configuration: CalendarConfiguration
    var strings: L10n { configuration.strings }
    @Published var display: CalendarDisplay {
        didSet {
            guard display != oldValue else { return }
            refreshConfiguration()
            defaults?.set(try? JSONEncoder().encode(display), forKey: Self.displayKey)
        }
    }
    @Published var editing: Appointment?
    @Published var search = false
    @Published var jump = false
    @Published var error: String?
    private let store: LocalEventStore
    private var readFailed = false

    init(file: URL = URL.applicationSupportDirectory
        .appending(path: "WalnutCalendar/events.json"),
         service: any CalendarService = SystemCalendar(), defaults: UserDefaults? = nil) {
        self.service = service
        self.defaults = defaults
        let savedDisplay = defaults?.data(forKey: Self.displayKey).flatMap {
            try? JSONDecoder().decode(CalendarDisplay.self, from: $0)
        } ?? CalendarDisplay()
        display = savedDisplay
        let initial = CalendarConfiguration(display: savedDisplay)
        configuration = initial
        page = CalendarPage(selecting: Date(), calendar: initial.calendar)
        preferences = defaults?.data(forKey: Self.sourceKey).flatMap {
            try? JSONDecoder().decode(CalendarPreferences.self, from: $0)
        } ?? CalendarPreferences()
        store = LocalEventStore(file: file)
        do {
            local = Agenda(events: try store.read())
            agenda = local
        } catch {
            readFailed = true
            self.error = strings.text("error.read", file.path, error.localizedDescription)
        }
    }

    func refreshConfiguration(system: Locale = .current, timeZone: TimeZone = .current,
                              previousToday: Date? = nil, now: Date = Date()) {
        sheetRevision += 1
        configuration = CalendarConfiguration(display: display, system: system, timeZone: timeZone)
        let calendar = configuration.calendar
        if page.timeZone != calendar.timeZone {
            page = page.changingZone(to: calendar, previousToday: previousToday ?? now, now: now)
            revision += 1
            loadedRange = nil
            self.system.holidays.removeAll()
        } else if page.identifier != calendar.identifier {
            if let selected = page.selected {
                select(selected)
            } else {
                // Anchor an unselected page near its middle when month boundaries change.
                let anchor = Calendar.gregorian.date(byAdding: .day, value: 14, to: page.month) ?? page.month
                page = CalendarPage(browsing: anchor, today: now, calendar: calendar)
            }
        }
    }

    func select(_ date: Date) {
        page = CalendarPage(selecting: date, calendar: configuration.calendar)
    }

    func show(_ destination: CalendarPage) {
        guard destination.identifier == configuration.calendar.identifier,
              destination.timeZone == configuration.calendar.timeZone else { return }
        page = destination
    }

    func moveMonth(_ amount: Int) {
        page = page.moving(amount)
    }

    func add() {
        editing = .draft(on: page.selected ?? page.month)
    }

    func openSources() {
        showDisplaySettings = false
        showSources = true
    }

    func save(_ appointment: Appointment) throws {
        guard appointment.origin == nil, appointment.valid else { throw InvalidAppointment() }
        try write(id: appointment.id, replacement: appointment)
        select(appointment.start)
    }

    func delete(_ appointment: Appointment) throws {
        guard appointment.origin == nil else { throw InvalidAppointment() }
        try write(id: appointment.id, replacement: nil)
    }

    private func write(id: UUID, replacement: Appointment?) throws {
        guard !readFailed else { throw CocoaError(.fileReadCorruptFile) }
        let expected = local.events.first { $0.id == id }
        local = Agenda(events: try store.update(id: id, expected: expected, replacement: replacement))
        merge()
    }

    private func merge() {
        sheetRevision += 1
        agenda = Agenda(events: (local.events + system.events).sorted { $0.start < $1.start })
    }

    func dayNotes(_ date: Date) -> DayNotes {
        let civil = configuration.civilCalendar
        let titles = system.holidays[civil.startOfDay(for: date)] ?? []
        return DayNotes(date, calendar: civil, subscribed: titles,
                        publicHolidays: configuration.publicHolidays, display: configuration.annotations,
                        showSubscriptions: display.subscribedHolidays, strings: strings)
    }

    var destinations: [CalendarSource] {
        system.sources.filter { $0.writable && preferences.visible.contains($0.id) }
    }

    func connect() async {
        guard !refreshing else { return }
        refreshing = true
        do {
            guard try await service.request() else { throw CalendarFailure.denied }
            var options = preferences
            options.connected = true
            configure(options)
            await reload()
        } catch {
            syncFailure = error
            refreshing = false
        }
    }

    func configure(_ options: CalendarPreferences) {
        revision += 1
        loadedRange = nil
        preferences = options
        defaults?.set(try? JSONEncoder().encode(options), forKey: Self.sourceKey)
        refreshing = false
        syncFailure = nil
        system = CalendarSnapshot(sources: options.connected ? system.sources : [])
        merge()
    }

    func reload(force: Bool = true) async {
        guard preferences.connected else { return }
        let calendar = configuration.calendar
        func window(_ radius: Int) -> DateInterval? {
            guard let start = calendar.date(byAdding: .month, value: -radius, to: page.month),
                  let end = calendar.date(byAdding: .month, value: radius + 1, to: page.month) else { return nil }
            return DateInterval(start: calendar.startOfDay(for: start), end: calendar.startOfDay(for: end))
        }
        // Two months on either side cover adjacent sheets and their overflow cells.
        // Keep extra room for paging. Only search needs the full 25-month window.
        if !force, !refreshing, let loadedRange, let required = window(search ? 12 : 2),
           loadedRange.start <= required.start, loadedRange.end >= required.end { return }
        guard let range = window(search ? 12 : 4) else { return }
        revision += 1
        let current = revision
        refreshing = true
        defer { if current == revision { refreshing = false } }
        do {
            var snapshot = try await service.load(preferences, range: range)
            guard current == revision else { return }
            loadedRange = range
            syncFailure = nil
            snapshot.reuseIDs(from: system)
            guard snapshot != system else { return }
            let needsMerge = snapshot.events != system.events || snapshot.holidays != system.holidays
            system = snapshot
            guard needsMerge else { return }
        } catch {
            guard current == revision else { return }
            loadedRange = nil
            system = CalendarSnapshot()
            syncFailure = error
        }
        merge()
    }

    func commit(_ draft: Appointment, destination: String) async throws {
        guard draft.valid else { throw InvalidAppointment() }
        if destination.isEmpty, draft.origin == nil {
            try save(draft)
            return
        }
        guard destinations.contains(where: { $0.id == destination }),
              !local.events.contains(where: { $0.id == draft.id }),
              draft.origin.map({ $0.editable && $0.calendarID == destination }) ?? true
        else { throw CalendarFailure.unavailable }
        try await service.save(draft, to: destination)
        select(draft.start)
        await reload()
    }

    func remove(_ event: Appointment) async throws {
        guard let origin = event.origin else { try delete(event); return }
        guard origin.editable, destinations.contains(where: { $0.id == origin.calendarID }) else {
            throw CalendarFailure.unavailable
        }
        try await service.delete(event)
        await reload()
    }
}
