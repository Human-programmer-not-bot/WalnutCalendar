import Foundation
import Combine

// A month can be open without a selected day. This value also travels with a
// printed sheet so the curl and the live page use exactly the same selection.
struct CalendarPage: Hashable {
    let month: Date
    let selected: Date?

    init(selecting date: Date) {
        let calendar = Calendar.gregorian
        month = calendar.dateInterval(of: .month, for: date)!.start
        selected = calendar.startOfDay(for: date)
    }

    init(browsing date: Date, today: Date = Date()) {
        let calendar = Calendar.gregorian
        let interval = calendar.dateInterval(of: .month, for: date)!
        month = interval.start
        selected = calendar.isDate(date, equalTo: today, toGranularity: .month) ? calendar.startOfDay(for: today) : nil
    }

    func moving(_ amount: Int, today: Date = Date()) -> Self {
        guard let next = Calendar.gregorian.date(byAdding: .month, value: amount, to: month) else { return self }
        return Self(browsing: next, today: today)
    }

    func marksToday(_ date: Date, today: Date) -> Bool {
        let calendar = Calendar.gregorian
        return calendar.isDate(date, inSameDayAs: today) && calendar.isDate(date, equalTo: month, toGranularity: .month)
    }
}

struct Month {
    let calendar: Calendar
    let start: Date
    let days: [Date]

    init(containing date: Date, calendar: Calendar = .gregorian) {
        self.calendar = calendar
        let first = calendar.dateInterval(of: .month, for: date)!.start
        start = first
        let offset = (calendar.component(.weekday, from: first) + 5) % 7
        let count = calendar.range(of: .day, in: .month, for: first)!.count
        let rows = max(5, (offset + count + 6) / 7)
        days = (0..<(rows * 7)).map {
            calendar.date(byAdding: .day, value: $0 - offset, to: first)!
        }
    }

    func contains(_ date: Date) -> Bool {
        calendar.isDate(start, equalTo: date, toGranularity: .month)
    }
}

extension Calendar {
    static var gregorian: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .autoupdatingCurrent
        calendar.firstWeekday = 2
        return calendar
    }
    static let weekdays = ["一", "二", "三", "四", "五", "六", "日"]
    func weekdayName(_ date: Date) -> String {
        "星期" + Self.weekdays[(component(.weekday, from: date) + 5) % 7]
    }

    func clockTime(_ date: Date) -> String {
        String(format: "%02d:%02d", component(.hour, from: date), component(.minute, from: date))
    }
}

enum Tag: String, Codable, CaseIterable {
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

    func matching(_ query: String) -> [Appointment] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return events.filter {
            term.isEmpty || $0.title.localizedCaseInsensitiveContains(term) ||
                $0.notes.localizedCaseInsensitiveContains(term)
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
    var syncError: String? { syncFailure?.localizedDescription }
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
    @Published private(set) var page = CalendarPage(selecting: Date())
    @Published var display: CalendarDisplay {
        didSet {
            guard display != oldValue else { return }
            sheetRevision += 1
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
        display = defaults?.data(forKey: Self.displayKey).flatMap {
            try? JSONDecoder().decode(CalendarDisplay.self, from: $0)
        } ?? CalendarDisplay()
        preferences = defaults?.data(forKey: Self.sourceKey).flatMap {
            try? JSONDecoder().decode(CalendarPreferences.self, from: $0)
        } ?? CalendarPreferences()
        store = LocalEventStore(file: file)
        do {
            local = Agenda(events: try store.read())
            agenda = local
        } catch {
            readFailed = true
            self.error = "无法读取日程，已暂停写入以保护原文件。\n\(file.path)\n\(error.localizedDescription)"
        }
    }

    func select(_ date: Date) {
        page = CalendarPage(selecting: date)
    }

    func show(_ destination: CalendarPage) {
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
        DayNotes(date, subscribed: system.holidays[Calendar.gregorian.startOfDay(for: date)] ?? [],
                 display: display)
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
        let calendar = Calendar.gregorian
        func window(_ radius: Int) -> DateInterval? {
            guard let start = calendar.date(byAdding: .month, value: -radius, to: page.month),
                  let end = calendar.date(byAdding: .month, value: radius + 1, to: page.month) else { return nil }
            return DateInterval(start: start, end: end)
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
