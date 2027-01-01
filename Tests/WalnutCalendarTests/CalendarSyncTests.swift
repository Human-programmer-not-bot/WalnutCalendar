import Foundation
import Testing
@testable import WalnutCalendar

private actor FakeCalendar: CalendarService {
    var allowed: Bool
    var needsConsent = false
    private(set) var requests = 0
    private(set) var loads = 0
    private(set) var lastRange: DateInterval?
    private(set) var stored: [Appointment] = []
    private let sources = [
        CalendarSource(id: "home", name: "iCloud · 家庭", writable: true, subscribed: false),
        CalendarSource(id: "feed", name: "节假日", writable: false, subscribed: true)
    ]

    init(allowed: Bool = true) { self.allowed = allowed }
    func revoke() { allowed = false }
    func resetConsent() { needsConsent = true }

    func request() -> Bool {
        requests += 1
        needsConsent = false
        return allowed
    }

    func load(_ preferences: CalendarPreferences, range: DateInterval) throws -> CalendarSnapshot {
        loads += 1
        lastRange = range
        if needsConsent { throw CalendarFailure.needsConsent }
        guard allowed else { throw CalendarFailure.denied }
        var snapshot = CalendarSnapshot(sources: sources)
        for event in stored where event.overlaps(range) {
            guard let id = event.origin?.calendarID,
                  preferences.visible.contains(id) || preferences.holidays.contains(id) else { continue }
            snapshot.include(event, asHoliday: preferences.holidays.contains(id), within: range)
        }
        return snapshot
    }

    func save(_ draft: Appointment, to id: String) {
        var event = draft
        event.origin = SystemOrigin(calendarID: id, calendarName: id, identifier: event.id.uuidString,
                                    modified: nil, allDay: id == "feed", editable: id == "home")
        delete(event)
        stored.append(event)
    }

    func delete(_ event: Appointment) {
        stored.removeAll { $0.id == event.id }
    }
}

@MainActor
struct CalendarSyncTests {
    let file = URL.temporaryDirectory.appending(path: UUID().uuidString)
    let day = Calendar.gregorian.date(from: DateComponents(year: 2026, month: 10, day: 1))!

    @Test func displayPersistsIndependentlyOfSync() async throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let service = FakeCalendar()
        let model = CalendarModel(file: file, service: service, defaults: defaults)
        model.select(day)
        #expect(model.display == CalendarDisplay())
        await model.connect()
        var prefs = model.preferences
        prefs.setVisible("home", true)
        model.configure(prefs)
        let event = Appointment(title: "保留", start: day, end: day.addingTimeInterval(3600))
        await service.save(event, to: "home")
        await model.reload()
        let events = model.agenda.events
        #expect(events.count == 1)
        let loads = await service.loads
        model.display.alternateCalendar = .off
        model.display.eventDots = false
        model.display.sidebar = false
        #expect(model.agenda.events == events)
        #expect(await service.loads == loads)
        let reopened = CalendarModel(file: file, service: service, defaults: defaults)
        #expect(reopened.display == CalendarDisplay(alternateCalendar: .off, eventDots: false, sidebar: false))
        #expect(reopened.preferences == prefs)
        reopened.display.schedule = false
        reopened.display.festivals = false
        #expect(CalendarModel(file: file, defaults: defaults).display == reopened.display)
    }

    @Test func leapMonthLoadsSystemEventsAndSubscriptions() async throws {
        let service = FakeCalendar()
        let model = CalendarModel(file: file, service: service)
        let start = Calendar.gregorian.date(from: DateComponents(year: 2025, month: 7, day: 25))!
        let end = start.addingTimeInterval(3600)
        await service.save(Appointment(title: "Meeting", start: start, end: end), to: "home")
        await service.save(Appointment(title: "School", start: start, end: end), to: "feed")
        model.configure(CalendarPreferences(connected: true, visible: ["home"], holidays: ["feed"]))
        model.display = CalendarDisplay(primaryCalendar: .chinese, language: .english, region: "US")
        model.select(start)
        await model.reload()
        let range = try #require(await service.lastRange)
        #expect(range.start == model.page.moving(-4).month)
        #expect(range.end == model.page.moving(5).month)
        #expect(model.dayNotes(start).festivals == ["School"])
        #expect(model.agenda.events(on: start).map(\.title) == ["Meeting"])
        model.display.primaryCalendar = .hebrew
        #expect(model.dayNotes(start).festivals == ["School"])
        #expect(model.agenda.events(on: start).map(\.title) == ["Meeting"])
        #expect(await service.loads == 1)
    }

    @Test func pagingReusesRangeAndSearchExpandsIt() async throws {
        let service = FakeCalendar()
        let model = CalendarModel(file: file, service: service)
        model.select(day)
        model.configure(CalendarPreferences(connected: true, visible: ["home"]))
        let nextYear = Calendar.gregorian.date(byAdding: .year, value: 1, to: day)!
        await service.save(Appointment(title: "年会", start: nextYear, end: nextYear.addingTimeInterval(60)), to: "home")
        await model.reload()
        #expect(model.agenda.events.isEmpty)
        let revision = model.sheetRevision
        model.moveMonth(1)
        await model.reload(force: false)
        #expect(await service.loads == 1)
        await model.reload()
        #expect(await service.loads == 2)
        #expect(model.sheetRevision == revision)
        model.search = true
        await model.reload(force: false)
        #expect(model.agenda.matching("年会").count == 1)
        let range = await service.lastRange
        #expect(range?.start == Calendar.gregorian.date(byAdding: .month, value: -12, to: model.page.month))
        #expect(range?.end == Calendar.gregorian.date(byAdding: .month, value: 13, to: model.page.month))
        model.search = false
        model.moveMonth(15)
        await model.reload(force: false)
        #expect(await service.loads == 4)
        await service.revoke()
        await model.reload()
        #expect(model.agenda.events.isEmpty)
        #expect(model.syncError != nil)
    }

    @Test func recurringIDsRemainStableAfterRefresh() {
        let origin = SystemOrigin(calendarID: "home", calendarName: "家庭", identifier: "series",
                                  modified: nil, allDay: false, editable: false)
        let events = [day, day.addingTimeInterval(3600)].map {
            Appointment(title: "课程", start: $0, end: $0.addingTimeInterval(60), origin: origin)
        }
        let previous = CalendarSnapshot(events: events)
        var next = CalendarSnapshot(events: events.map { event in
            var copy = event
            copy.id = UUID()
            return copy
        })
        next.reuseIDs(from: previous)
        #expect(next == previous)
    }

    @Test func permissionIsExplicit() async {
        let service = FakeCalendar(allowed: false)
        let model = CalendarModel(file: file, service: service)
        await model.reload()
        #expect(await service.requests == 0)
        #expect(await service.loads == 0)
        await model.connect()
        #expect(!model.preferences.connected)
        #expect(model.syncError != nil)
        #expect(await service.requests == 1)
        #expect(await service.loads == 0)
    }

    @Test func consentAfterUpdatePreservesSelection() async {
        let service = FakeCalendar()
        let model = CalendarModel(file: file, service: service)
        let selection = CalendarPreferences(connected: true, visible: ["home"], holidays: ["feed"], destination: "home")
        model.configure(selection)
        await service.resetConsent()
        await model.reload()
        await model.reload()
        #expect(model.needsCalendarConsent)
        #expect(await service.requests == 0)
        await model.connect()
        await model.reload()
        #expect(model.preferences == selection)
        #expect(model.syncError == nil)
        #expect(!model.needsCalendarConsent)
        #expect(await service.requests == 1)
        await service.revoke()
        await model.reload()
        #expect(!model.needsCalendarConsent)
        #expect(await service.requests == 1)
    }

    @Test func localAndCloudStaySeparate() async throws {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appending(path: "events.json")
        let service = FakeCalendar()
        let model = CalendarModel(file: file, service: service)
        let local = Appointment(title: "本地", start: day, end: day.addingTimeInterval(60))
        try model.save(local)
        await model.connect()
        #expect(model.preferences.connected)
        #expect(model.destinations.isEmpty)
        var options = model.preferences
        options.setVisible("home", true)
        options.setVisible("feed", true)
        options.destination = "home"
        model.configure(options)
        await model.reload()
        #expect(model.destinations.map(\.id) == ["home"])
        #expect(await service.stored.isEmpty)
        let new = Appointment(title: "周会", start: day.addingTimeInterval(120), end: day.addingTimeInterval(180))
        await #expect(throws: CalendarFailure.unavailable) { try await model.commit(new, destination: "feed") }
        await #expect(throws: CalendarFailure.unavailable) { try await model.commit(local, destination: "home") }
        try await model.commit(new, destination: "home")
        var remote = try #require(model.agenda.events.last)
        #expect(remote.origin?.calendarID == "home")
        remote.title = "会议"
        try await model.commit(remote, destination: "home")
        try model.save(local)
        #expect(model.agenda.events.map(\.title) == ["本地", "会议"])
        #expect(CalendarModel(file: file).agenda.events == [local])
        #expect(throws: InvalidAppointment.self) { try model.save(remote) }
        model.configure(CalendarPreferences())
        #expect(model.agenda.events == [local])
        #expect(await service.stored == [remote])
        model.configure(options)
        await model.reload()
        try await model.remove(remote)
        #expect(await service.stored.isEmpty)
        #expect(model.agenda.events == [local])
    }

    @Test func subscriptionUsesExclusiveEndAndClearsOnRevocation() async throws {
        let service = FakeCalendar()
        let model = CalendarModel(file: file, service: service)
        model.select(day)
        model.display.region = "CN"
        let next = Calendar.gregorian.date(byAdding: .day, value: 1, to: day)!
        let end = Calendar.gregorian.date(byAdding: .day, value: 2, to: day)!
        await service.save(Appointment(title: "补班", start: day, end: end), to: "feed")
        await model.connect()
        #expect(model.agenda.events.isEmpty)
        var options = model.preferences
        options.setVisible("feed", true)
        model.configure(options)
        await model.reload()
        let event = try #require(model.agenda.events.first)
        await #expect(throws: CalendarFailure.unavailable) { try await model.remove(event) }
        options.setHoliday("feed", true)
        #expect(options.visible.isEmpty)
        model.configure(options)
        await model.reload()
        #expect(model.agenda.events.isEmpty)
        #expect(model.dayNotes(day).schedule == .work)
        #expect(model.dayNotes(next).schedule == .work)
        #expect(model.system.holidays[end] == nil)
        #expect(DayNotes(day, subscribed: ["国庆节", "放假", " 国庆节 "]).festivals == ["国庆节"])
        await service.revoke()
        await model.reload()
        #expect(model.syncError != nil)
        #expect(model.system.sources.isEmpty)
        #expect(model.system.holidays.isEmpty)
        #expect(model.dayNotes(day).schedule == .rest)
    }

    @Test func migrateSingleHolidayCalendarAndCombineSources() async throws {
        let old = Data(#"{"connected":true,"visible":["home"],"holidays":"feed","destination":"home"}"#.utf8)
        var prefs = try JSONDecoder().decode(CalendarPreferences.self, from: old)
        #expect(prefs.holidays == ["feed"])
        prefs.setHoliday("home", true)
        #expect(prefs.holidays == ["home", "feed"])
        #expect(prefs.destination.isEmpty && prefs.visible.isEmpty)
        let data = try JSONEncoder().encode(prefs)
        #expect(try JSONDecoder().decode(CalendarPreferences.self, from: data) == prefs)
        let service = FakeCalendar()
        let model = CalendarModel(file: file, service: service)
        model.display = CalendarDisplay(region: "US", localHolidays: false)
        model.select(day)
        for id in prefs.holidays {
            await service.save(Appointment(title: "Festival", start: day, end: day.addingTimeInterval(3600)), to: id)
        }
        await service.save(Appointment(title: "School", start: day, end: day.addingTimeInterval(3600)), to: "home")
        model.configure(prefs)
        await model.reload()
        #expect(model.dayNotes(day).festivals == ["Festival", "School"])
        #expect(model.agenda.events.isEmpty)
        prefs.setHoliday("home", false)
        model.configure(prefs)
        await model.reload()
        #expect(model.dayNotes(day).festivals == ["Festival"])
    }

    @Test func hiddenOrHolidaySourceCannotRemainDefault() {
        var prefs = CalendarPreferences(connected: true, visible: ["home"], destination: "home")
        prefs.setHoliday("home", true)
        #expect(prefs.visible.isEmpty && prefs.destination.isEmpty)
        prefs.setHoliday("home", false)
        prefs.setVisible("home", true)
        prefs.destination = "home"
        prefs.setVisible("home", false)
        #expect(prefs.destination.isEmpty)
    }
}
