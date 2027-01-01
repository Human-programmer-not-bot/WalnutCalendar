import Foundation
import Testing
import AppKit
@testable import WalnutCalendar

struct CalendarTests {
    @Test func fourDirections() {
        #expect(MonthSwipe(x: -80, y: 15, threshold: 38)?.step == 1)
        #expect(MonthSwipe(x: 12, y: -60, threshold: 38)?.step == 1)
        #expect(MonthSwipe(x: 100, y: -50, threshold: 38)?.step == -1)
        #expect(MonthSwipe(x: -17, y: 60, threshold: 38)?.step == -1)
        #expect(MonthSwipe(x: 1, y: 10, threshold: 38) == nil)
    }

    @Test func oneTurnPerGesture() {
        var scroll = MonthScroll()
        #expect(scroll.feed(x: 1, y: -15, time: 0, phase: .began, momentum: [], precise: true) == nil)
        #expect(scroll.feed(x: 3, y: -30, time: 0.02, phase: .changed, momentum: [], precise: true) == .up)
        #expect(scroll.feed(x: 0, y: -95, time: 0.08, phase: .changed, momentum: [], precise: true) == nil)
        #expect(scroll.feed(x: 0, y: -110, time: 0.45, phase: [], momentum: .changed, precise: true) == nil)
        #expect(scroll.feed(x: -86, y: 0, time: 0.50, phase: .began, momentum: [], precise: true) == .left)
        #expect(scroll.feed(x: 0, y: 0, time: 0.53, phase: .ended, momentum: [], precise: true) == nil)
        #expect(scroll.feed(x: 12, y: 2, time: 0.6, phase: .began, momentum: [], precise: true) == nil)
        #expect(scroll.feed(x: 35, y: 4, time: 0.64, phase: .changed, momentum: [], precise: true) == .right)
    }

    @Test func mouseWheelBursts() {
        var scroll = MonthScroll()
        #expect(scroll.feed(x: 0, y: -1, time: 0, phase: [], momentum: [], precise: false) == .up)
        #expect(scroll.feed(x: 0, y: -3, time: 0.03, phase: [], momentum: [], precise: false) == nil)
        #expect(scroll.feed(x: 0, y: 1, time: 0.5, phase: [], momentum: [], precise: false) == .down)
    }

    let cal = Calendar.gregorian
    func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0) -> Date {
        cal.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    @Test func referenceMonth() {
        var monday = cal
        monday.firstWeekday = 2
        let month = Month(containing: date(2026, 12, 29), calendar: monday)
        #expect(month.days.count == 35)
        #expect(month.days.first == date(2026, 11, 30))
        #expect(month.days.last == date(2027, 1, 3))
        #expect(month.days[29] == date(2026, 12, 29))
        #expect(cal.weekdayName(month.days[29], locale: Locale(identifier: "zh_CN")) == "星期二")
    }

    @Test func onlyTodayGetsLacquer() {
        let today = date(2026, 12, 29, 16)
        let page = CalendarPage(selecting: date(2026, 12, 15))
        #expect(page.marksToday(date(2026, 12, 29), today: today))
        #expect(!page.marksToday(date(2026, 12, 15), today: today))
        let january = page.moving(1, today: today)
        #expect(january.selected == nil)
        // December 29 is visible as a gray overflow cell on the January sheet.
        let days = Month(containing: january.month).days
        #expect(days.contains(date(2026, 12, 29)))
        #expect(!days.contains { january.marksToday($0, today: today) })
        let januarySelection = CalendarPage(selecting: date(2027, 1, 29))
        #expect(!januarySelection.marksToday(date(2027, 1, 29), today: today))
        #expect(januarySelection.moving(-1, today: today).selected == date(2026, 12, 29))
    }

    @Test func noMonthEndDrift() {
        let today = date(2024, 1, 31)
        let page = CalendarPage(selecting: today)
        let february = page.moving(1, today: today)
        #expect(february.selected == nil)
        let march = february.moving(1, today: today)
        #expect(march.selected == nil)
        #expect(march.moving(-2, today: today) == page)
        #expect(page.moving(12, today: today).selected == nil)
    }

    @Test func leapAndSixWeeks() {
        let feb = Month(containing: date(2024, 2, 1))
        #expect(feb.days.filter(feb.contains).count == 29)
        var monday = cal
        monday.firstWeekday = 2
        let aug = Month(containing: date(2026, 8, 1), calendar: monday)
        #expect(aug.days.count == 42)
        #expect(aug.days.last == date(2026, 9, 6))
    }

    @Test func midnightIsExclusive() {
        let event = Appointment(title: "跨年", start: date(2026, 12, 31, 22), end: date(2027, 1, 2))
        let agenda = Agenda(events: [event])
        #expect(agenda.events(on: date(2026, 12, 31)) == [event])
        #expect(agenda.events(on: date(2027, 1, 1)) == [event])
        #expect(agenda.events(on: date(2027, 1, 2)).isEmpty)
    }

    @Test func clockUsesTwoDigits() {
        let locale = Locale(identifier: "en_GB")
        #expect(cal.clockTime(date(2026, 12, 29, 12), locale: locale) == "12:00")
        #expect(cal.clockTime(date(2026, 12, 29, 9).addingTimeInterval(300), locale: locale) == "09:05")
    }

    @MainActor @Test func localStorage() throws {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appending(path: "events.json")
        let model = CalendarModel(file: file)
        #expect(model.error == nil)
        model.select(date(2026, 12, 31))
        model.moveMonth(1)
        #expect(model.page.month == date(2027, 1, 1))
        model.moveMonth(1)
        #expect(model.page.month == date(2027, 2, 1))
        var item = Appointment.draft(on: model.page.month)
        #expect(!item.valid)
        item.title = "旅行"
        item.notes = "Tokyo"
        try model.save(item)
        item.title = "出差"
        try model.save(item)
        let reopened = CalendarModel(file: file)
        #expect(reopened.agenda.events == [item])
        #expect(reopened.agenda.matching("tokyo") == [item])
        try reopened.delete(item)
        #expect(CalendarModel(file: file).agenda.events.isEmpty)
    }

    @MainActor @Test func damagedDataDoesNotGetReplaced() throws {
        let file = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        let bytes = Data("bad json".utf8)
        try bytes.write(to: file)
        let model = CalendarModel(file: file)
        #expect(model.error != nil)
        var item = Appointment.draft(on: Date())
        item.title = "测试"
        #expect(throws: (any Error).self) { try model.save(item) }
        #expect(try Data(contentsOf: file) == bytes)
    }
}
