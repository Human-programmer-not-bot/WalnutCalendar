import Foundation
import Testing
@testable import WalnutCalendar

private actor FakeCalendar: CalendarService {
    var allowed: Bool
    var needsConsent = false
    private(set) var requests = 0
    private(set) var loads = 0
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
        if needsConsent { throw CalendarFailure.needsConsent }
        guard allowed else { throw CalendarFailure.denied }
        var snapshot = CalendarSnapshot(sources: sources)
        for event in stored where event.overlaps(range) {
            guard let id = event.origin?.calendarID,
                  preferences.visible.contains(id) || preferences.holidays == id else { continue }
            snapshot.include(event, asHoliday: preferences.holidays == id, within: range)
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
        let selection = CalendarPreferences(connected: true, visible: ["home"], holidays: "feed", destination: "home")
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
        defer { try? FileManager.default.removeItem(at: file) }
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
        options.setHolidays("feed")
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

    @Test func hiddenOrHolidaySourceCannotRemainDefault() {
        var prefs = CalendarPreferences(connected: true, visible: ["home"], destination: "home")
        prefs.setHolidays("home")
        #expect(prefs.visible.isEmpty && prefs.destination.isEmpty)
        prefs.setHolidays("")
        prefs.setVisible("home", true)
        prefs.destination = "home"
        prefs.setVisible("home", false)
        #expect(prefs.destination.isEmpty)
    }
}
