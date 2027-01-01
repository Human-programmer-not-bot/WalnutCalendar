import Foundation
import Testing
@testable import WalnutCalendar

struct PublicHolidayTests {
    private func date(_ value: Int, _ calendar: Calendar = .gregorian) -> Date {
        calendar.date(from: DateComponents(year: value / 10000, month: value / 100 % 100, day: value % 100))!
    }

    @Test func offlineCatalogIsCompleteAndValid() throws {
        let catalog = PublicHolidays.catalog
        #expect(catalog.count == 246)
        #expect(catalog["CN"] == nil)
        #expect(Bundle.walnut.url(forResource: "Holidays-LICENSE", withExtension: "txt") != nil)
        var calendar = Calendar.gregorian
        calendar.timeZone = .gmt
        var validDays = Set<Int>()
        for year in 2021...2032 {
            for month in 1...12 {
                let start = year * 10000 + month * 100
                let days = try #require(calendar.range(of: .day, in: .month, for: date(start + 1, calendar)))
                validDays.formUnion(days.map { start + $0 })
            }
        }
        for (code, entries) in catalog {
            let days = entries.flatMap(\.days)
            #expect(!days.isEmpty, "\(code)")
            #expect(Set(days).count == days.count, "\(code)")
            #expect(validDays.isSuperset(of: days), "\(code)")
            #expect(entries.allSatisfy { $0.names["en"] != nil && !$0.names.values.contains("") }, "\(code)")
        }
        #expect(!PublicHolidays.available("US", in: 2033))
        #expect(!PublicHolidays.available("LK", in: 2032))
    }

    @MainActor @Test func offlineHolidaysFollowRegionAndLanguage() {
        let model = CalendarModel(file: URL.temporaryDirectory.appending(path: UUID().uuidString))
        let cases: [(String, AppLanguage, Int, String)] = [
            ("US", .english, 20260703, "Independence Day (observed)"),
            ("US", .simplifiedChinese, 20260704, "独立日"),
            ("US", .english, 20261126, "Thanksgiving Day"),
            ("GB", .english, 20260525, "Spring Bank Holiday"),
            ("JP", .japanese, 20260922, "国民の休日"),
            ("KR", .korean, 20260925, "추석"),
            ("TH", .thai, 20260413, "วันสงกรานต์"),
            ("FR", .french, 20260714, "Fête nationale"),
            ("DE", .german, 20261003, "Tag der Deutschen Einheit"),
            ("ES", .spanish, 20261012, "Fiesta Nacional de España"),
            ("BR", .portuguese, 20260907, "Independência do Brasil"),
            ("IT", .italian, 20260602, "Festa della Repubblica"),
            ("HK", .traditionalChinese, 20260701, "香港特別行政區成立紀念日"),
            ("TW", .traditionalChinese, 20261010, "國慶日")
        ]
        for (region, language, day, title) in cases {
            model.display = CalendarDisplay(language: language, region: region)
            let notes = model.dayNotes(date(day))
            #expect(notes.festivals == [title])
            #expect(notes.schedule == nil)
            #expect(notes.details.contains(title))
        }
        #expect(model.agenda.events.isEmpty)
        #expect(!model.preferences.connected)
        model.display = CalendarDisplay(language: .simplifiedChinese, region: "US")
        #expect(model.dayNotes(date(20260703)).compactFestival == "补休")
        #expect(model.dayNotes(date(20260704)).compactFestival == "独立日")
    }

    @MainActor @Test func automaticRegionChangesDoNotRemovePinnedHolidays() {
        let model = CalendarModel(file: URL.temporaryDirectory.appending(path: UUID().uuidString))
        model.display = CalendarDisplay(language: .english, holidayRegions: ["JP"])
        model.refreshConfiguration(system: Locale(identifier: "en_US"))
        #expect(model.dayNotes(date(20260704)).festivals == ["Independence Day"])
        model.refreshConfiguration(system: Locale(identifier: "en_GB"))
        #expect(model.dayNotes(date(20260704)).details.isEmpty)
        #expect(model.dayNotes(date(20260720)).details == "Marine Day (JP)")
        #expect(model.dayNotes(date(20330720)).details.isEmpty)
    }

    @Test func observedNewYearIsCivilDateAcrossTimeZones() {
        let config = CalendarConfiguration(display: CalendarDisplay(language: .english, region: "US"))
        for zone in [-11, 0, 14] {
            var calendar = config.calendar
            calendar.timeZone = TimeZone(secondsFromGMT: zone * 3600)!
            let notes = DayNotes(date(20211231, calendar), calendar: calendar,
                                 publicHolidays: config.publicHolidays, display: config.annotations, strings: config.strings)
            #expect(notes.details == "New Year's Day (observed)")
        }
    }

    @MainActor @Test func pinningAndTurningOffLocalHolidays() throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let file = URL.temporaryDirectory.appending(path: suite)
        let model = CalendarModel(file: file, defaults: defaults)
        model.display = CalendarDisplay(language: .english, region: "US", holidayRegions: ["GB", "US", "JP"])
        #expect(model.configuration.publicHolidays.regions == ["US", "GB", "JP"])
        #expect(model.dayNotes(date(20261225)).festivals == ["Christmas Day"])
        #expect(model.dayNotes(date(20261225)).details == "Christmas Day (US, GB)")
        let revision = model.sheetRevision
        model.display.region = "DE"
        #expect(model.sheetRevision > revision)
        #expect(model.dayNotes(date(20261003)).festivals == ["German Unity Day"])
        #expect(model.dayNotes(date(20260704)).details == "Independence Day (US)")
        model.display.localHolidays = false
        #expect(model.dayNotes(date(20261003)).details.isEmpty)
        #expect(CalendarModel(file: file, defaults: defaults).display == model.display)
        model.display.resetRegionalOverrides()
        #expect(model.display.holidayRegions == ["US", "JP", "GB"])
        model.display.region = "CN"
        #expect(model.dayNotes(date(20261225)).festivals == ["Christmas Day"])
        model.display.holidayRegions.removeAll()
        model.display.region = "US"
        model.display.localHolidays = false
        #expect(model.dayNotes(date(20260704)).details.isEmpty)
    }

    @Test func subscriptionWinsAcrossLanguages() {
        let config = CalendarConfiguration(display: CalendarDisplay(language: .simplifiedChinese, region: "US"))
        let subscriptions = ["Independence Day", "  independence  day ", "School"]
        let notes = DayNotes(date(20260704), subscribed: subscriptions, publicHolidays: config.publicHolidays,
                             display: config.annotations, strings: config.strings)
        #expect(notes.festivals == ["Independence Day", "School"])
        let hidden = DayNotes(date(20260704), subscribed: subscriptions, publicHolidays: config.publicHolidays,
                              display: config.annotations, showSubscriptions: false, strings: config.strings)
        #expect(hidden.festivals == ["独立日"])
    }
}
