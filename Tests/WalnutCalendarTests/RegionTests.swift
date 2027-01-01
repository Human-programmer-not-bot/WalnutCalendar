import Foundation
import Testing
@testable import WalnutCalendar

struct RegionTests {
    private func date(_ month: Int, _ day: Int, hour: Int = 0) -> Date {
        Calendar.gregorian.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour))!
    }

    @Test func regionalAnnotationsAreIndependentOfLanguage() {
        for region in ["CN", "HK", "MO", "TW", "US", "GB", "JP", "KR", "TH", "DE", "BR"] {
            for language in [AppLanguage.simplifiedChinese, .english] {
                let display = CalendarDisplay(language: language)
                let config = CalendarConfiguration(display: display, system: Locale(identifier: "en_" + region))
                let notes = DayNotes(date(2, 17), display: config.annotations, strings: config.strings)
                #expect(config.region == region)
                #expect(!notes.lunar.isEmpty == ["CN", "HK", "MO", "TW"].contains(region))
                #expect(!notes.festivals.isEmpty == (region == "CN"))
                #expect((notes.schedule == .rest) == (region == "CN"))
            }
        }
    }

    @Test func firstDayAndWeekendAreIndependent() {
        let system = Locale(identifier: "en_US")
        for (region, first, weekends) in [
            ("US", 1, [1, 7]), ("GB", 2, [1, 7]), ("CN", 2, [1, 7]), ("EG", 7, [6, 7])
        ] {
            let config = CalendarConfiguration(display: CalendarDisplay(language: .english, region: region), system: system)
            let calendar = config.calendar
            #expect(calendar.firstWeekday == first)
            #expect((1...7).filter { calendar.isDateInWeekend(date(2, $0)) } == weekends)
            let month = Month(containing: date(2, 1), calendar: calendar)
            #expect(calendar.component(.weekday, from: month.days[0]) == first)
            #expect(month.days.filter(month.contains).count == 28)
            #expect(config.strings.weekdays(firstWeekday: first)[0] == calendar.shortStandaloneWeekdaySymbols[first - 1])
        }
        for day in 1...7 {
            let display = CalendarDisplay(language: .english, region: "US", firstWeekday: day)
            let calendar = CalendarConfiguration(display: display, system: system).calendar
            let month = Month(containing: date(8, 1), calendar: calendar)
            #expect(calendar.component(.weekday, from: month.days[0]) == day)
            #expect(month.days.filter(month.contains).count == 31)
            #expect(month.days.count == 35 || month.days.count == 42)
        }
    }

    @Test func localFormatsAndOverrides() {
        let system = Locale(identifier: "en_US@fw=mon;hours=h23")
        let auto = CalendarConfiguration(display: CalendarDisplay(language: .simplifiedChinese), system: system)
        #expect(auto.calendar.firstWeekday == 2)
        #expect(auto.defaultClock == .twentyFourHour)
        #expect(auto.strings.locale.hourCycle == .zeroToTwentyThree)
        let time = date(9, 17, hour: 15)
        var display = CalendarDisplay(language: .english, region: "US")
        let us = CalendarConfiguration(display: display, system: system)
        #expect(us.strings.date(time, style: .numeric) == "9/17/2026")
        #expect(us.calendar.clockTime(time, locale: us.strings.locale).hasSuffix("PM"))
        for language in AppLanguage.allCases {
            let settings = CalendarDisplay(language: language, region: "US")
            let localized = CalendarConfiguration(display: settings, system: system)
            #expect(localized.strings.locale.hourCycle == .oneToTwelve)
            #expect(localized.calendar.firstWeekday == 1)
        }
        display.clock = .twentyFourHour
        let military = CalendarConfiguration(display: display, system: system)
        #expect(military.calendar.clockTime(time, locale: military.strings.locale) == "15:00")
        #expect(military.strings.date(time, style: .numeric, time: .shortened).hasSuffix("15:00"))
        display.region = "GB"
        display.clock = .twelveHour
        let gb = CalendarConfiguration(display: display, system: system)
        #expect(gb.strings.date(time, style: .numeric) == "17/09/2026")
        #expect(gb.calendar.clockTime(time, locale: gb.strings.locale).lowercased().contains("pm"))
        #expect(gb.calendar.timeZone == us.calendar.timeZone)
    }

    @Test func migrationAndReset() throws {
        let data = Data(#"{"language":"fr","sidebar":false,"lunar":true,"festivals":false,"schedule":false}"#.utf8)
        var display = try JSONDecoder().decode(CalendarDisplay.self, from: data)
        let us = Locale(identifier: "en_US")
        let existing = CalendarConfiguration(display: display, system: us)
        #expect(existing.annotations.lunar)
        #expect(!display.subscribedHolidays)
        display.region = "CN"
        display.firstWeekday = 7
        display.clock = .twelveHour
        #expect(!CalendarConfiguration(display: display, system: us).annotations.schedule)
        let saved = try JSONEncoder().encode(display)
        #expect(try JSONDecoder().decode(CalendarDisplay.self, from: saved) == display)
        display.resetRegionalOverrides()
        #expect(display == CalendarDisplay(sidebar: false, language: .french, region: "CN", subscribedHolidays: false))
        #expect(CalendarConfiguration(display: display, system: us).annotations.schedule)
        let invalid = Data(#"{"region":"XX","firstWeekday":9,"clock":"invalid","eventDots":false}"#.utf8)
        #expect(try JSONDecoder().decode(CalendarDisplay.self, from: invalid) == CalendarDisplay(eventDots: false))
    }

    @Test func menuBarPreferenceSurvivesResetAndUpgrade() throws {
        let decoder = JSONDecoder()
        for json in ["{}", #"{"menuBar":"invalid"}"#] {
            #expect(try decoder.decode(CalendarDisplay.self, from: Data(json.utf8)).menuBar)
        }
        var display = CalendarDisplay(menuBar: false, region: "CN", firstWeekday: 1)
        display.resetRegionalOverrides()
        let saved = try JSONEncoder().encode(display)
        #expect(try decoder.decode(CalendarDisplay.self, from: saved) == CalendarDisplay(menuBar: false, region: "CN"))
    }

    @MainActor @Test func preferencesSurviveSystemChanges() throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let file = URL.temporaryDirectory.appending(path: suite)
        let model = CalendarModel(file: file, defaults: defaults)
        model.select(date(2, 17))
        let page = model.page
        model.refreshConfiguration(system: Locale(identifier: "en_US"))
        #expect(model.dayNotes(date(2, 17)).details.isEmpty)
        let revision = model.sheetRevision
        model.refreshConfiguration(system: Locale(identifier: "zh_CN"))
        #expect(model.sheetRevision > revision)
        #expect(model.dayNotes(date(2, 17)).schedule == .rest)
        model.display = CalendarDisplay(alternateCalendar: .calendar(.chinese), region: "US", firstWeekday: 3, clock: .twentyFourHour)
        model.refreshConfiguration(system: Locale(identifier: "zh_CN"))
        #expect(model.configuration.calendar.firstWeekday == 3)
        #expect(model.configuration.annotations.lunar)
        #expect(model.dayNotes(date(2, 17)).schedule == nil)
        #expect(model.page == page)
        #expect(CalendarModel(file: file, defaults: defaults).display == model.display)
    }

    @Test func foreignRegionKeepsChosenSubscription() {
        let foreign = CalendarConfiguration(display: CalendarDisplay(region: "US"))
        let notes = DayNotes(date(10, 1), subscribed: ["School Holiday"], display: foreign.annotations)
        #expect(notes.details == "School Holiday")
        #expect(notes.schedule == nil)
    }
}
