import Foundation

/// Foundation can render a lunar leap month as "M06bis" and its year as
/// the index in the 60-year cycle. Use the year in which lunar New Year fell.
struct LunarDate {
    private static let months = ["正","二","三","四","五","六","七","八","九","十","冬","腊"]
    private static let days = [
        "初一","初二","初三","初四","初五","初六","初七","初八","初九","初十",
        "十一","十二","十三","十四","十五","十六","十七","十八","十九","二十",
        "廿一","廿二","廿三","廿四","廿五","廿六","廿七","廿八","廿九","三十"
    ]
    let day: String
    let month: String
    let full: String
    let short: String

    init(month: Int, day: Int, leap: Bool, strings: L10n) {
        let traditional = strings.locale.language.script == "Hant"
        let name = month == 12 && traditional ? "臘" : Self.months[month - 1]
        let number = strings.isChinese ? name : String(month)
        let monthNumber = strings.isChinese ? name + "月" : number
        self.day = Self.dayLabel(day, in: strings)
        self.month = strings.text(leap ? "lunar.leapMonth" : "lunar.month", number)
        full = strings.text(leap ? "lunar.leapDate" : "lunar.date", monthNumber, self.day)
        let compact = leap ? strings.text("lunar.shortLeap", number) : number
        short = strings.isChinese ? (day == 1 ? self.month : self.day) : strings.text("lunar.short", compact, self.day)
    }

    static func dayLabel(_ day: Int, in strings: L10n) -> String {
        strings.isChinese ? days[day - 1] : String(day)
    }

    init(_ date: Date, calendar: Calendar, strings: L10n) {
        let parts = calendar.dateComponents([.month, .day, .isLeapMonth], from: date)
        self.init(month: parts.month!, day: parts.day!, leap: parts.isLeapMonth == true, strings: strings)
    }

    static func year(of date: Date, calendar: Calendar) -> Int {
        var civil = Calendar.gregorian
        civil.timeZone = calendar.timeZone
        let start = calendar.dateInterval(of: .year, for: date)!.start
        return civil.component(.year, from: start)
    }

    static func months(in year: Date, calendar: Calendar) -> [Date] {
        let interval = calendar.dateInterval(of: .year, for: year)!
        var result = [Date]()
        var month = interval.start
        while month < interval.end {
            result.append(month)
            guard let next = calendar.dateInterval(of: .month, for: month)?.end, next > month else { break }
            month = next
        }
        return result
    }

    static func changingYear(of date: Date, to year: Int, calendar: Calendar) -> Date {
        let start = calendar.dateInterval(of: .year, for: date)!.start
        let offset = year - Self.year(of: date, calendar: calendar)
        guard let target = calendar.date(byAdding: .year, value: offset, to: start) else { return date }
        let current = calendar.dateComponents([.month, .day, .isLeapMonth], from: date)
        let candidates = months(in: target, calendar: calendar).filter {
            calendar.component(.month, from: $0) == current.month
        }
        // Adding a year to a leap month directly can advance to the next
        // numbered month. Prefer the regular namesake if there is no leap one.
        guard let month = current.isLeapMonth == true ? candidates.last : candidates.first else { return date }
        return replacing(date, month: month, day: current.day!, calendar: calendar)
    }

    static func replacing(_ date: Date, month: Date, day: Int, calendar: Calendar) -> Date {
        let count = calendar.range(of: .day, in: .month, for: month)!.count
        let first = calendar.dateInterval(of: .month, for: month)!.start
        guard let target = calendar.date(byAdding: .day, value: min(day, count) - 1, to: first) else { return date }
        let time = calendar.dateComponents([.hour, .minute, .second], from: date)
        return calendar.date(bySettingHour: time.hour!, minute: time.minute!, second: time.second!, of: target) ?? target
    }
}

extension L10n {
    func monthTitle(_ date: Date, calendar: Calendar) -> String {
        if calendar.identifier == .chinese && !isChinese {
            let label = LunarDate(date, calendar: calendar, strings: self)
            return "\(LunarDate.year(of: date, calendar: calendar)) · \(label.month)"
        }
        return date.formatted(calendar.dateStyle.year().month(.wide))
    }

    func fullDate(_ date: Date, calendar: Calendar) -> String {
        if calendar.identifier == .chinese && !isChinese {
            let label = LunarDate(date, calendar: calendar, strings: self)
            return "\(LunarDate.year(of: date, calendar: calendar)) · \(label.full)"
        }
        return date.formatted(calendar.dateStyle.year().month(.wide).day())
    }
}
