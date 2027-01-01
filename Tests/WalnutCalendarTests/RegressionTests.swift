import Darwin
import Foundation
import Testing
@testable import WalnutCalendar

struct RegressionTests {
    private let calendar = Calendar.gregorian

    private func date(_ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour, minute: minute))!
    }

    @Test func midnightIsNotInPreviousMonth() {
        let midnight = date(10, 1)
        #expect(CalendarPage(browsing: date(9, 30), today: midnight).selected == nil)
        #expect(CalendarPage(browsing: midnight, today: midnight).selected == midnight)
    }

    @Test func lateDraftRollsForward() {
        let now = date(12, 31, 23, 40)
        let draft = Appointment.draft(on: date(12, 31), now: now)
        #expect(draft.start == date(12, 31, 23).addingTimeInterval(3600))
        #expect(draft.end.timeIntervalSince(draft.start) == 3600)
        #expect(Appointment.draft(on: date(1, 2), now: now).start == date(1, 2, 9))
    }

    @Test func prefsWithMissingOrInvalidFields() throws {
        let data = Data(#"{"lunar":false,"schedule":"old","sidebar":false,"extra":true}"#.utf8)
        let display = try JSONDecoder().decode(CalendarDisplay.self, from: data)
        #expect(display == CalendarDisplay(alternateCalendar: .off, sidebar: false))
    }

    @Test func holidayNamesAreIndependentOfWorkBadges() {
        let chinese = L10n(language: "zh-Hans")
        for label in ["国庆节（休）", "国庆节[休]", "国庆节 放假", "国庆节（班）", "国庆节-补班",
                      "国庆节（放假调休）", "国庆节（调休上班）"] {
            let hidden = DayNotes(date(10, 1), subscribed: [label],
                                  display: DayAnnotations(alternate: nil, schedule: false), strings: chinese)
            #expect(hidden.details == "国庆节")
            #expect(hidden.compactFestival == "国庆节")
            #expect(hidden.schedule == nil)
        }
        let work = DayNotes(date(10, 1), subscribed: ["国庆节（班）"],
                            display: DayAnnotations(alternate: nil), strings: chinese)
        #expect(work.details == "国庆节 · 补班")
    }

    @Test func monthIndexRespectsDayBoundaries() {
        let events = [
            Appointment(title: "跨月", start: date(1, 1), end: date(10, 2)),
            Appointment(title: "跨日", start: date(10, 1, 18), end: date(10, 3, 10)),
            Appointment(title: "之后", start: date(10, 4), end: date(12, 1))
        ]
        let agenda = Agenda(events: events)
        let days = agenda.byDay(in: DateInterval(start: date(10, 1), end: date(10, 4)))
        #expect(days.count == 3)
        for d in 1...3 {
            #expect(days[date(10, d)] == agenda.events(on: date(10, d)))
        }
    }

    @MainActor @Test func busyWriterDoesNotReplaceFile() throws {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appending(path: "events.json")
        let model = CalendarModel(file: file)
        let item = Appointment(title: "已保存", start: date(5, 1), end: date(5, 2))
        try model.save(item)
        let lock = open(file.appendingPathExtension("lock").path, O_RDWR | O_EXLOCK | O_NONBLOCK)
        try #require(lock >= 0)
        defer { close(lock) }
        #expect(throws: LocalWriteError.busy) { try model.delete(item) }
        #expect(CalendarModel(file: file).agenda.events == [item])
    }

    @MainActor @Test func independentWritersMergeButStaleEditAndDeletionFail() throws {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appending(path: "events.json")
        let a = CalendarModel(file: file)
        let b = CalendarModel(file: file)
        var first = Appointment(title: "工作", start: date(5, 1), end: date(5, 2))
        let second = Appointment(title: "休息", start: date(5, 2), end: date(5, 3))
        try a.save(first)
        try b.save(second)
        #expect(CalendarModel(file: file).agenda.events == [first, second])
        let old = first
        first.title = "工作已更新"
        try a.save(first)
        var conflict = old
        conflict.title = "旧副本修改"
        #expect(throws: LocalWriteError.conflict) { try b.save(conflict) }
        #expect(throws: LocalWriteError.conflict) { try b.delete(old) }
        #expect(CalendarModel(file: file).agenda.events == [first, second])
        try a.delete(first)
        #expect(throws: LocalWriteError.conflict) { try b.save(conflict) }
        #expect(CalendarModel(file: file).agenda.events == [second])
    }

    @MainActor @Test func backupsRotateAndCorruptionAfterLaunchIsPreserved() throws {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = LocalEventStore(file: folder.appending(path: "events.json"))
        let model = CalendarModel(file: store.file)
        var item = Appointment(title: "备份", start: date(6, 1), end: date(6, 2))
        for index in 1...8 {
            item.title = String(index)
            try model.save(item)
        }
        try model.delete(item)
        let files = try FileManager.default.contentsOfDirectory(at: store.backups, includingPropertiesForKeys: nil)
        #expect(files.count == 5)
        let copies = try files.flatMap { try LocalEventStore(file: $0).read() }
        #expect(copies.contains(item))
        #expect(copies.map(\.title).sorted() == ["4", "5", "6", "7", "8"])
        let invalid = Data("invalid".utf8)
        try invalid.write(to: store.file)
        #expect(throws: (any Error).self) { try model.save(item) }
        #expect(try Data(contentsOf: store.file) == invalid)
    }
}
