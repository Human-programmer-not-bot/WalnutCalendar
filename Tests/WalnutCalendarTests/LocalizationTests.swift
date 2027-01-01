import Foundation
import Testing
@testable import WalnutCalendar

struct LocalizationTests {
    private let english = L10n(language: "en", locale: Locale(identifier: "en_US"))
    private let chinese = L10n(language: "zh-Hans", locale: Locale(identifier: "zh_CN"))

    @Test func catalogsAgree() throws {
        func catalog(_ language: String) throws -> [String: String] {
            let name = try #require(Bundle.walnut.localizations.first { $0.lowercased() == language.lowercased() })
            let folder = try #require(Bundle.walnut.url(forResource: name, withExtension: "lproj"))
            let data = try Data(contentsOf: folder.appending(path: "Localizable.strings"))
            let plist = try PropertyListSerialization.propertyList(from: data, format: nil)
            return try #require(plist as? [String: String])
        }
        let en = try catalog("en")
        let formats = { (s: String) in s.matches(of: #/%@|%ld/#).map { String($0.output) } }
        for language in AppLanguage.allCases where language != .system {
            let translations = try catalog(language.rawValue)
            #expect(Set(en.keys) == Set(translations.keys))
            let strings = language.strings
            for (key, value) in en {
                let translation = try #require(translations[key])
                #expect(!translation.isEmpty)
                #expect(formats(value) == formats(translation))
                #expect(strings.text(key) == translation)
            }
        }
    }

    @MainActor @Test func languageChangesRefreshSheetsAndPersist() throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let file = URL.temporaryDirectory.appending(path: suite)
        let model = CalendarModel(file: file, defaults: defaults)
        let date = try #require(Calendar.gregorian.date(from: DateComponents(year: 2026, month: 2, day: 17)))
        model.select(date)
        model.display.eventDots = false
        model.display.region = "CN"
        #expect(model.display.language == .system)
        let labels: [(AppLanguage, String, String)] = [
            (.simplifiedChinese, "今天", "春节"), (.traditionalChinese, "今天", "春節"),
            (.english, "Today", "Spring Festival"),
            (.japanese, "今日", "春節"), (.korean, "오늘", "춘절"),
            (.thai, "วันนี้", "ตรุษจีน"), (.french, "Aujourd’hui", "Nouvel An chinois"),
            (.german, "Heute", "Chinesisches Neujahr"), (.spanish, "Hoy", "Año Nuevo chino"),
            (.portuguese, "Hoje", "Ano-Novo Chinês"), (.italian, "Oggi", "Capodanno cinese")
        ]
        #expect(Set(labels.map { $0.0 }) == Set(AppLanguage.allCases).subtracting([.system]))
        for (language, today, festival) in labels {
            let revision = model.sheetRevision
            model.display.language = language
            #expect(model.sheetRevision > revision)
            #expect(model.page.selected == date)
            #expect(model.strings.text("calendar.today") == today)
            #expect(model.dayNotes(date).festivals == [festival])
            #expect(model.strings.locale.calendar.identifier == .gregorian)
            #expect(model.strings.weekdays(firstWeekday: model.configuration.calendar.firstWeekday).count == 7)
            #expect(model.strings.message(for: CalendarFailure.denied) == model.strings.text("error.denied"))
            let reopened = CalendarModel(file: file, defaults: defaults)
            #expect(reopened.display.language == language)
            #expect(!reopened.display.eventDots)
            #expect(reopened.strings.text("calendar.today") == today)
        }
        #expect(AppLanguage.french.strings.eventCount(0) == "0 événement")
        model.display.language = .system
        #expect(model.strings.text("calendar.today") == L10n.system.text("calendar.today"))
        #expect(CalendarModel(file: file, defaults: defaults).display.language == .system)
    }

    @Test func chineseScriptAndLunarLabels() throws {
        let traditional = L10n(language: "zh-Hant", locale: Locale(identifier: "zh_CN"))
        let simplified = L10n(language: "zh-Hans", locale: Locale(identifier: "zh_TW"))
        #expect(traditional.locale.language.script == "Hant")
        #expect(simplified.locale.language.script == "Hans")
        let calendar = Calendar.gregorian
        let eve = try #require(calendar.date(from: DateComponents(year: 2026, month: 2, day: 16)))
        #expect(DayNotes(eve, strings: traditional).lunar.hasPrefix("臘月"))
        #expect(DayNotes(eve, strings: simplified).lunar.hasPrefix("腊月"))
        let leapDay = try #require(calendar.date(from: DateComponents(year: 2025, month: 7, day: 25)))
        #expect(DayNotes(leapDay, strings: traditional).shortAlternate == "閏六月")
        let double = try #require(calendar.date(from: DateComponents(year: 2020, month: 10, day: 1)))
        #expect(DayNotes(double, strings: traditional).compactFestival == "中秋國慶")
        let date = try #require(calendar.date(from: DateComponents(year: 2026, month: 10, day: 1)))
        let title = "國慶節（調休補班）"
        let work = DayNotes(date, subscribed: [title], display: DayAnnotations(alternate: nil), strings: traditional)
        #expect(work.details == "國慶節 · 補班")
        #expect(DayNotes(date, subscribed: [title], strings: simplified).festivals == ["國慶節"])
    }

    @Test func invalidLanguageKeepsOtherPreferences() throws {
        let data = Data(#"{"language":"unknown","lunar":false}"#.utf8)
        let display = try JSONDecoder().decode(CalendarDisplay.self, from: data)
        #expect(display == CalendarDisplay(alternateCalendar: .off, language: .system))
    }

    @Test func weekdaysAndTimes() throws {
        let calendar = Calendar.gregorian
        let day = try #require(calendar.date(from: DateComponents(year: 2026, month: 2, day: 17, hour: 15)))
        #expect(english.weekdays(firstWeekday: 2) == ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"])
        #expect(chinese.weekdays(firstWeekday: 2) == ["一", "二", "三", "四", "五", "六", "日"])
        #expect(calendar.weekdayName(day, locale: english.locale) == "Tuesday")
        #expect(calendar.clockTime(day, locale: english.locale).hasSuffix("PM"))
        #expect(english.date(day, style: .long) == "February 17, 2026")
        #expect(chinese.date(day, style: .long) == "2026年2月17日")
    }

    @Test func translatedLabels() throws {
        #expect(english.text("app.name") == "Walnut Calendar")
        #expect(chinese.text("app.name") == "胡桃日历")
        #expect(english.eventCount(0) == "0 events")
        #expect(english.eventCount(1) == "1 event")
        #expect(english.eventCount(2) == "2 events")
        #expect(chinese.eventCount(1) == "1 项日程")
        #expect(english.text("error.read", "events.json", "Error").hasSuffix("\nevents.json\nError"))
        let tag = try JSONDecoder().decode(WalnutCalendar.Tag.self, from: Data(#""琥珀""#.utf8))
        #expect(english.text(tag.rawValue) == "Amber")
        #expect(tag == .amber)
    }

    @Test func lunarAnnotationsAndSubscriptions() throws {
        let date = try #require(Calendar.gregorian.date(from: DateComponents(year: 2026, month: 2, day: 17)))
        let holiday = DayNotes(date, strings: english)
        #expect(holiday.details == "Lunar month 1, day 1 · Spring Festival · Day off")
        #expect(holiday.shortAlternate == "1")
        #expect(holiday.compactFestival == "Spring Fest.")
        let work = DayNotes(date, subscribed: ["春节（班）", "Family dinner"], strings: english)
        #expect(work.festivals == ["春节", "Family dinner"])
        #expect(work.schedule == .work)
        #expect(work.details.hasSuffix("Makeup workday"))
        let custom = DayNotes(date, subscribed: ["Spring Festival"], strings: english)
        #expect(custom.festivals == ["Spring Festival"])
        let leap = try #require(Calendar.gregorian.date(from: DateComponents(year: 2025, month: 7, day: 25)))
        let leapDay = DayNotes(leap, strings: english)
        #expect(leapDay.shortAlternate == "6L/1")
        #expect(leapDay.details == "Lunar leap month 6, day 1")
    }
}
