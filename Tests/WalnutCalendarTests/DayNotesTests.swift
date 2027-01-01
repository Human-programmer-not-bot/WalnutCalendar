import Foundation
import Testing
@testable import WalnutCalendar

struct DayNotesTests {
    private let chinese = L10n(language: "zh-Hans")

    private func notes(_ year: Int, _ month: Int, _ day: Int, zone: Int = 8) -> DayNotes {
        var calendar = Calendar.gregorian
        calendar.timeZone = TimeZone(secondsFromGMT: 3600 * zone)!
        let date = calendar.date(from: DateComponents(year: year, month: month, day: day))!
        return DayNotes(date, calendar: calendar, strings: chinese)
    }

    @Test func lunarHolidays() {
        #expect(notes(2026, 2, 16).festivals == ["除夕"])
        #expect(notes(2026, 2, 17).lunar == "正月初一")
        #expect(notes(2026, 2, 17).festivals == ["春节"])
        #expect(notes(2026, 6, 19).festivals == ["端午节"])
        #expect(notes(2026, 9, 25).festivals == ["中秋节"])
        #expect(notes(2027, 2, 5).festivals == ["除夕"])
        #expect(notes(2027, 2, 6, zone: -8).lunar == "正月初一")
        #expect(notes(2027, 2, 6, zone: 13).lunar == "正月初一")
        #expect(notes(2025, 7, 25).shortAlternate == "闰六月")
        #expect(notes(2020, 10, 1).festivals == ["中秋节", "国庆节"])
        #expect(notes(2020, 10, 1).compactFestival == "中秋国庆")
    }

    @Test func holidaysAndWorkdays() {
        #expect(notes(2025, 4, 4).festivals == ["清明节"])
        #expect(notes(2026, 4, 5).festivals == ["清明节"])
        #expect(notes(2027, 4, 5).festivals == ["清明节"])
        #expect(notes(2025, 2, 4).schedule == .rest)
        #expect(notes(2026, 2, 14).schedule == .work)
        #expect(notes(2026, 2, 15).schedule == .rest)
        #expect(notes(2027, 1, 31).schedule == .work)
        #expect(notes(2027, 6, 9).schedule == .rest)
        #expect(notes(2028, 1, 1).schedule == nil)
        #expect(notes(2028, 1, 1).festivals == ["元旦"])
    }

    @Test func independentAnnotations() throws {
        let day = try #require(Calendar.gregorian.date(from: DateComponents(year: 2026, month: 2, day: 17)))
        var options = DayAnnotations()
        options.alternate = nil
        let holiday = DayNotes(day, display: options, strings: chinese)
        #expect(holiday.shortAlternate.isEmpty)
        #expect(holiday.compactFestival == "春节")
        #expect(holiday.details == "春节 · 放假")

        options.festivals = false
        #expect(DayNotes(day, subscribed: ["自定义节日"], display: options, showSubscriptions: false, strings: chinese).details == "放假")
        options.schedule = false
        let plain = DayNotes(day, subscribed: ["补班"], display: options, strings: chinese)
        #expect(plain.details.isEmpty)
        #expect(plain.schedule == nil)

        options.alternate = Calendar(identifier: .chinese)
        let lunar = DayNotes(day, display: options, strings: chinese)
        #expect(lunar.shortAlternate == "正月")
        #expect(lunar.details == "农历正月初一")
    }
}
