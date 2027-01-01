import Foundation
import Testing
@testable import WalnutCalendar

struct CalendarSystemTests {
    private func date(_ year: Int, _ month: Int, _ day: Int, in zone: TimeZone = .current) -> Date {
        var calendar = Calendar.gregorian
        calendar.timeZone = zone
        return calendar.date(from: DateComponents(year: year, month: month, day: day))!
    }

    @Test func automaticChoicesAndManualOverrides() throws {
        let system = Locale(identifier: "en_US@calendar=hebrew")
        var display = CalendarDisplay(language: .english)
        let auto = CalendarConfiguration(display: display, system: system)
        #expect(auto.primary == .hebrew)
        #expect(auto.annotations.alternate?.identifier == .gregorian)
        display.region = "TH"
        let thailand = CalendarConfiguration(display: display, system: system)
        #expect(thailand.primary == .buddhist)
        #expect(thailand.strings.date(date(2026, 4, 13), style: .long).contains("2569"))
        #expect(thailand.alternateYear(on: date(2026, 4, 13)) == "2026")
        display.primaryCalendar = .gregorian
        display.alternateCalendar = .calendar(.persian)
        let manual = CalendarConfiguration(display: display, system: system)
        #expect(manual.calendar.identifier == .gregorian)
        #expect(manual.annotations.alternate?.identifier == .persian)
        display.primaryCalendar = .persian
        #expect(CalendarConfiguration(display: display, system: system).annotations.alternate == nil)
        display.resetRegionalOverrides()
        #expect(display == CalendarDisplay(language: .english, region: "TH"))
        display.region = "CN"
        #expect(CalendarConfiguration(display: display, system: system).annotations.lunar)
        display.region = "US"
        #expect(CalendarConfiguration(display: display, system: system).annotations.alternate == nil)
    }

    @Test func preferencesUpgradeAndRoundTrip() throws {
        let decoder = JSONDecoder()
        for value in [true, false] {
            let old = Data("{\"lunar\":\(value),\"language\":\"ja\"}".utf8)
            let migrated = try decoder.decode(CalendarDisplay.self, from: old)
            #expect(migrated.alternateCalendar == (value ? .calendar(.chinese) : .off))
            #expect(migrated.language == .japanese)
        }
        let data = Data(#"{"primaryCalendar":"future","alternateCalendar":"invalid","sidebar":false}"#.utf8)
        #expect(try decoder.decode(CalendarDisplay.self, from: data) == CalendarDisplay(sidebar: false))
        for system in CalendarSystem.allCases {
            let display = CalendarDisplay(primaryCalendar: system, alternateCalendar: .calendar(.hebrew))
            let saved = try JSONEncoder().encode(display)
            #expect(try decoder.decode(CalendarDisplay.self, from: saved) == display)
        }
    }

    @Test(arguments: CalendarSystem.allCases)
    func gridAndPageRoundTrip(_ system: CalendarSystem) throws {
        let display = CalendarDisplay(primaryCalendar: system, language: .english, region: "US", firstWeekday: 2)
        let config = CalendarConfiguration(display: display)
        #expect(config.strings.locale.calendar.identifier == system.identifier)
        for timeZone in ["America/Los_Angeles", "Asia/Shanghai", "Pacific/Kiritimati"] {
            let zone = try #require(TimeZone(identifier: timeZone))
            var calendar = config.calendar
            calendar.timeZone = zone
            let selected = date(2024, 1, 20, in: zone)
            var page = CalendarPage(selecting: selected, calendar: calendar)
            for _ in 0..<30 {
                let next = page.moving(1, today: selected)
                let month = Month(containing: page.month, calendar: calendar)
                let actual = month.days.filter(month.contains)
                #expect(calendar.component(.weekday, from: month.days[0]) == 2)
                #expect(actual.first == page.month)
                #expect((28...31).contains(actual.count))
                #expect(calendar.date(byAdding: .day, value: actual.count, to: page.month) == next.month)
                #expect(next.moving(-1, today: selected).month == page.month)
                #expect(page.marksToday(page.month, today: page.month))
                #expect(!page.marksToday(next.month, today: next.month))
                page = next
            }
        }
    }

    @Test func leapMonthsAndEras() {
        let chinese = CalendarSystem.chinese.calendar(in: Locale(identifier: "zh_Hans_CN"))
        let leap = CalendarPage(selecting: date(2025, 7, 25), calendar: chinese)
        #expect(leap.month == date(2025, 7, 25))
        #expect(leap.moving(-1).month == date(2025, 6, 25))
        #expect(leap.moving(1).month == date(2025, 8, 23))
        #expect(leap.month.formatted(chinese.dateStyle.year().month(.wide)).contains("闰六月"))
        let hebrew = CalendarSystem.hebrew.calendar(in: Locale(identifier: "en_US"))
        let firstAdar = CalendarPage(selecting: date(2024, 2, 15), calendar: hebrew)
        #expect(firstAdar.month == date(2024, 2, 10))
        #expect(firstAdar.moving(1).month == date(2024, 3, 11))
        #expect(firstAdar.moving(2).month == date(2024, 4, 9))
        let japanese = CalendarSystem.japanese.calendar(in: Locale(identifier: "ja_JP"))
        #expect(date(2019, 4, 30).formatted(japanese.dateStyle.year()).contains("平成31"))
        #expect(date(2019, 5, 1).formatted(japanese.dateStyle.year()).contains("令和"))
    }

    @MainActor @Test func calendarChangesPreserveSelectionAppointmentsAndHolidayDates() throws {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appending(path: "events.json")
        let model = CalendarModel(file: file)
        let day = date(2026, 7, 4)
        let appointment = Appointment(title: "Meeting", start: day, end: day.addingTimeInterval(3600))
        try model.save(appointment)
        let original = try Data(contentsOf: file)
        model.display = CalendarDisplay(language: .english, region: "US")
        for system in CalendarSystem.allCases {
            let revision = model.sheetRevision
            model.display.primaryCalendar = system
            #expect(model.sheetRevision > revision)
            #expect(model.page.selected == day)
            #expect(model.page.identifier == system.identifier)
            #expect(Month(containing: model.page.month, calendar: model.configuration.calendar).contains(day))
            #expect(model.dayNotes(day).festivals == ["Independence Day"])
            #expect(model.agenda.events(on: day, calendar: model.configuration.calendar) == [appointment])
        }
        #expect(try Data(contentsOf: file) == original)
    }

    @MainActor @Test func alternateCaptionsStayIndependentOfChineseFestivals() {
        let model = CalendarModel(file: URL.temporaryDirectory.appending(path: UUID().uuidString))
        let day = date(2026, 2, 17)
        model.display = CalendarDisplay(alternateCalendar: .calendar(.hebrew), language: .english, region: "CN")
        let holiday = model.dayNotes(day)
        #expect(holiday.festivals == ["Spring Festival"])
        #expect(holiday.schedule == .rest)
        #expect(holiday.lunar.isEmpty)
        #expect(holiday.details.contains("5786"))
        #expect(!holiday.shortAlternate.isEmpty)
        model.display.alternateCalendar = .off
        #expect(model.dayNotes(day).shortAlternate.isEmpty)
        #expect(model.dayNotes(day).details == "Spring Festival · Day off")
        model.display.alternateCalendar = .calendar(.japanese)
        #expect(model.dayNotes(day).shortAlternate.isEmpty)
        #expect(model.dayNotes(day).details.contains("Reiwa"))
    }
}
