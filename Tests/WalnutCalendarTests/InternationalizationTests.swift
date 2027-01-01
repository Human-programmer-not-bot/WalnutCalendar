import Foundation
import Testing
@testable import WalnutCalendar

struct InternationalizationTests {
    private let chinese = L10n(language: "zh-Hans", locale: Locale(identifier: "zh_CN"))

    private func date(_ year: Int, _ month: Int, _ day: Int, hour: Int = 0, zone: TimeZone = .current) -> Date {
        var calendar = Calendar.gregorian
        calendar.timeZone = zone
        return calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    @Test func eraChangeInsideOneMonth() {
        let calendar = CalendarSystem.japanese.calendar(in: Locale(identifier: "ja_JP"))
        let lastShowa = date(1989, 1, 7)
        let firstHeisei = date(1989, 1, 8)
        let page = CalendarPage(browsing: lastShowa, today: firstHeisei, calendar: calendar)
        let month = Month(containing: lastShowa, calendar: calendar)
        #expect(month.days.filter(month.contains).count == 31)
        #expect(page.selected == firstHeisei)
        #expect(page.marksToday(firstHeisei, today: firstHeisei))
        #expect(!month.contains(date(1989, 2, 1)))
        let strings = L10n(language: "ja", calendar: .japanese)
        #expect(strings.monthTitle(lastShowa, calendar: calendar).contains("昭和"))
        #expect(strings.monthTitle(firstHeisei, calendar: calendar).contains("平成"))
    }

    @Test func midnightDSTDoesNotHideEventDots() throws {
        var calendar = Calendar.gregorian
        calendar.timeZone = try #require(TimeZone(identifier: "America/Havana"))
        let second = date(2012, 4, 2, zone: calendar.timeZone)
        let month = Month(containing: second, calendar: calendar)
        #expect(calendar.component(.hour, from: month.start) == 1)
        #expect(month.days.allSatisfy { calendar.startOfDay(for: $0) == $0 })
        let item = Appointment(title: "Midnight", start: second, end: second.addingTimeInterval(1800))
        let events = Agenda(events: [item]).byDay(in: month.interval, calendar: calendar)
        #expect(month.days.compactMap { events[$0] } == [[item]])
        var snapshot = CalendarSnapshot()
        let feed = Appointment(title: "Break", start: month.start, end: second.addingTimeInterval(1800))
        snapshot.include(feed, asHoliday: true, within: month.interval, calendar: calendar)
        #expect(snapshot.holidays[second] == ["Break"])
    }

    @Test func languageRegionCalendarMatrix() {
        let sample = date(2026, 7, 4, hour: 15)
        for language in AppLanguage.allCases where language != .system {
            for region in ["US", "DE", "EG", "TH", "TW"] {
                for system in CalendarSystem.allCases {
                    let display = CalendarDisplay(primaryCalendar: system, language: language,
                                                  region: region, clock: .twentyFourHour, localHolidays: false)
                    let config = CalendarConfiguration(display: display)
                    let strings = config.strings
                    #expect(strings.languageCode == language.rawValue)
                    #expect(strings.locale.region?.identifier == region)
                    #expect(strings.locale.calendar.identifier == system.identifier)
                    #expect(strings.locale.hourCycle == .zeroToTwentyThree)
                    #expect(strings.weekdays(firstWeekday: config.calendar.firstWeekday).count == 7)
                    #expect(config.calendar.isDateInWeekend(sample))
                    #expect(!strings.monthTitle(sample, calendar: config.calendar).isEmpty)
                    #expect(!strings.fullDate(sample, calendar: config.calendar).isEmpty)
                    #expect(config.annotations.alternate?.identifier != config.calendar.identifier)
                }
            }
        }
    }

    @MainActor @Test func travelKeepsCivilSelectionAndFollowsToday() throws {
        let east = try #require(TimeZone(identifier: "Asia/Tokyo"))
        let west = try #require(TimeZone(identifier: "America/Los_Angeles"))
        let now = date(2026, 1, 1, hour: 5, zone: east)
        let model = CalendarModel(file: URL.temporaryDirectory.appending(path: UUID().uuidString))
        model.display = CalendarDisplay(language: .english, region: "US")
        model.refreshConfiguration(timeZone: east, now: now)
        model.select(date(2026, 7, 4, zone: east))
        let previous = model.page
        model.refreshConfiguration(timeZone: west, previousToday: now, now: now)
        let fourth = date(2026, 7, 4, zone: west)
        #expect(model.page.month == date(2026, 7, 1, zone: west))
        #expect(model.page.selected == fourth)
        #expect(model.dayNotes(fourth).festivals == ["Independence Day"])
        model.show(previous)
        #expect(model.page.selected == fourth)
        model.select(now)
        #expect(model.page.selected == date(2025, 12, 31, zone: west))
        model.refreshConfiguration(timeZone: east, previousToday: now, now: now)
        #expect(model.page.selected == date(2026, 1, 1, zone: east))
    }

    @Test func lunarInputAndLocalizedLeapMonth() {
        let day = date(2025, 7, 25, hour: 9)
        for language in AppLanguage.allCases where language != .system {
            let config = CalendarConfiguration(display: CalendarDisplay(primaryCalendar: .chinese, language: language, region: "US"))
            let strings = config.strings
            let header = strings.monthTitle(day, calendar: config.calendar)
            #expect(header.contains("2025"))
            #expect(!header.contains("6bis"))
            #expect(!strings.date(day, style: .numeric).contains("6bis"))
            let titles = LunarDate.months(in: day, calendar: config.calendar).map {
                LunarDate($0, calendar: config.calendar, strings: strings).month
            }
            #expect(Set(titles).count == 13)
        }
        let calendar = CalendarSystem.chinese.calendar(in: chinese.locale)
        #expect(LunarDate.year(of: date(2025, 1, 1), calendar: calendar) == 2024)
        let regular = LunarDate.changingYear(of: day, to: 2026, calendar: calendar)
        #expect(calendar.component(.month, from: regular) == 6)
        #expect(calendar.component(.hour, from: regular) == 9)
        let last = LunarDate.replacing(day, month: day, day: 30, calendar: calendar)
        #expect(last == date(2025, 8, 22, hour: 9))
    }

    @Test func holidaysAcrossGregorianNewYear() {
        let config = CalendarConfiguration(display: CalendarDisplay(primaryCalendar: .persian, region: "US"))
        let page = CalendarPage(selecting: date(2032, 12, 31), calendar: config.calendar)
        let coverage = config.publicHolidays.missingCoverage(in: page.interval, civil: config.civilCalendar)
        #expect(coverage.map(\.year) == [2033])
        #expect(coverage.first?.codes == ["US"])
        let off = CalendarConfiguration(display: CalendarDisplay(region: "AQ", localHolidays: false))
        #expect(off.publicHolidays.missingCoverage(in: page.interval, civil: off.civilCalendar).isEmpty)
    }

    @Test func subscriptionLabelsAndAliases() {
        let day = date(2026, 10, 1)
        let titles = ["不上班", "员工休假安排", "国庆节晚会", "春季班"]
        let notes = DayNotes(day, subscribed: titles, strings: chinese)
        #expect(notes.festivals == titles + ["国庆节"])
        #expect(notes.schedule == .rest)
        for conflict in [["休", "班"], ["班", "休"]] {
            #expect(DayNotes(day, subscribed: conflict, strings: chinese).schedule == .rest)
        }
        let holiday = DayNotes(date(2026, 1, 1), subscribed: ["New Year's Day", "New Year’s Day"], strings: chinese)
        #expect(holiday.festivals == ["New Year's Day"])
        let french = DayNotes(date(2026, 12, 25), subscribed: ["Noël"], strings: chinese)
        #expect(french.festivals == ["Noël"])
    }

    // https://www.hko.gov.hk/en/gts/time/calendar/pdf/files/2026e.pdf
    @Test func solarTermsAcrossAllLanguages() {
        let terms = ["小寒","大寒","立春","雨水","惊蛰","春分","清明节","谷雨","立夏","小满","芒种","夏至",
                     "小暑","大暑","立秋","处暑","白露","秋分","寒露","霜降","立冬","小雪","大雪","冬至"]
        let days = [5,20,4,18,5,20,5,20,5,21,5,21,7,23,7,23,7,23,8,23,7,22,7,22]
        for language in AppLanguage.allCases where language != .system {
            let strings = language.strings
            for (index, term) in terms.enumerated() {
                let day = date(2026, index / 2 + 1, days[index])
                let notes = DayNotes(day, strings: strings)
                #expect(notes.festivals.contains(strings.text(term)), "\(term) in \(language)")
                #expect(!notes.compactFestival.contains("short."))
            }
        }
        let solstice = date(2026, 12, 22)
        #expect(DayNotes(solstice, display: DayAnnotations(festivals: false)).festivals.isEmpty)
    }

    @Test func eventSearchMatchesDiacriticsAndFullWidthInput() {
        let item = Appointment(title: "Café", start: date(2026, 5, 1), end: date(2026, 5, 2), notes: "ＡＢＣ")
        let agenda = Agenda(events: [item])
        #expect(agenda.matching("cafe", strings: AppLanguage.french.strings) == [item])
        #expect(agenda.matching("abc", strings: AppLanguage.japanese.strings) == [item])
    }
}
