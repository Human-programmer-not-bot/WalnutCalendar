import Foundation

struct DayNotes {
    enum Schedule {
        case rest, work
        func badge(in strings: L10n) -> String {
            strings.text(self == .rest ? "schedule.offBadge" : "schedule.workBadge")
        }
    }

    let lunar: String
    let shortAlternate: String
    let alternateDate: String
    let festivals: [String]
    let schedule: Schedule?

    let compactFestival: String
    let details: String

    private static func compactChinese(_ festivals: [String]) -> String {
        let label = festivals.count > 1
            ? festivals.map { ($0.hasSuffix("节") || $0.hasSuffix("節")) ? String($0.dropLast()) : $0 }.joined()
            : festivals.first ?? ""
        return label.count > 4 ? String(label.prefix(3)) + "…" : label
    }

    // Map the displayed civil day to noon in Beijing, regardless of the Mac's time zone.
    private static let china: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 8 * 3600)!
        return calendar
    }()
    private static let chinese: Calendar = {
        var calendar = Calendar(identifier: .chinese)
        calendar.timeZone = china.timeZone
        return calendar
    }()

    private static let solarFestivals = [
        101: "元旦", 214: "情人节", 308: "妇女节", 312: "植树节", 501: "劳动节",
        504: "青年节", 601: "儿童节", 701: "建党节", 801: "建军节", 910: "教师节",
        1001: "国庆节", 1224: "平安夜", 1225: "圣诞节"
    ]
    private static let lunarFestivals = [
        101: "春节", 115: "元宵节", 202: "龙抬头", 505: "端午节", 707: "七夕",
        715: "中元节", 815: "中秋节", 909: "重阳节", 1208: "腊八节"
    ]

    private static let festivalAliases: [String: Set<String>] = {
        let translations = AppLanguage.allCases.filter { $0 != .system }.map(\.strings)
        let keys = Set(Array(solarFestivals.values) + Array(lunarFestivals.values) + terms + ["除夕"])
        var aliases: [String: Set<String>] = [:]
        for key in keys {
            aliases[key] = Set(translations.map { PublicHolidays.Holiday.key($0.text(key)) })
        }
        for (name, synonyms) in ["圣诞节": ["Christmas Day"], "春节": ["Chinese New Year", "Lunar New Year"],
                                 "除夕": ["Chinese New Year's Eve"], "清明节": ["Tomb-Sweeping Day"]] {
            aliases[name, default: []].formUnion(synonyms.map(PublicHolidays.Holiday.key))
        }
        return aliases
    }()

    // Parse only explicit workday labels. Free-form titles such as "不上班"
    // and "员工休假安排" must survive the merge unchanged.
    private static let markers: [(String, Schedule)] = [
        ("调休补班", .work), ("調休補班", .work), ("调休上班", .work), ("調休上班", .work),
        ("补班", .work), ("補班", .work), ("上班", .work), ("调班", .work), ("調班", .work),
        ("放假调休", .rest), ("放假調休", .rest), ("放假", .rest), ("休假", .rest),
        ("休", .rest), ("班", .work)
    ]
    private static let separators = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "·-—:："))

    private static func subscription(_ title: String) -> (String, Schedule?) {
        let label = title.trimmingCharacters(in: .whitespacesAndNewlines)
        for (marker, status) in markers {
            if label == marker { return ("", status) }
            for suffix in ["（" + marker + "）", "(" + marker + ")", "[" + marker + "]"] where label.hasSuffix(suffix) {
                return (String(label.dropLast(suffix.count)).trimmingCharacters(in: separators), status)
            }
            if marker.count > 1 && label.hasSuffix(marker) {
                let prefix = label.dropLast(marker.count)
                if let end = prefix.unicodeScalars.last, separators.contains(end) || "节節日".unicodeScalars.contains(end) {
                    return (String(prefix).trimmingCharacters(in: separators), status)
                }
            }
        }
        return (label, nil)
    }

    init(_ date: Date, calendar: Calendar = .gregorian, subscribed: [String] = [],
         publicHolidays: PublicHolidays? = nil, display: DayAnnotations = DayAnnotations(), showSubscriptions: Bool = true,
         strings: L10n = .system) {
        var civil = calendar.dateComponents([.year, .month, .day], from: date)
        let md = civil.month! * 100 + civil.day!
        let dayType = display.schedule ? Self.schedule(year: civil.year!, md: md) : nil
        var names: [String] = []
        var fullLunar = "", compactLunar = "", lunarDay = ""
        if display.lunar || display.festivals {
            civil.hour = 12
            let noon = Self.china.date(from: civil)!
            let parts = Self.chinese.dateComponents([.month, .day, .isLeapMonth], from: noon)
            let month = parts.month!, day = parts.day!
            let leap = parts.isLeapMonth == true
            if display.lunar {
                let label = LunarDate(month: month, day: day, leap: leap, strings: strings)
                lunarDay = label.day
                fullLunar = label.full
                compactLunar = label.short
            }
            if display.festivals {
                if !leap, let festival = Self.lunarFestivals[month * 100 + day] {
                    names.append(festival)
                }
                if month == 12 && day >= 29 {
                    let next = Self.chinese.dateComponents([.month, .day, .isLeapMonth], from: noon.addingTimeInterval(86400))
                    if next.month == 1, next.day == 1, next.isLeapMonth != true { names.append("除夕") }
                }
                if let festival = Self.solarFestivals[md] { names.append(festival) }
                if let term = Self.solarTerm(noon) { names.append(term) }
            }
        }
        lunar = fullLunar
        // A subscription can supply newer dates. Only explicit labels change work status.
        var incoming: [String] = []
        var seen: Set<String> = []
        var overrides: Set<Schedule> = []
        for title in subscribed where showSubscriptions || display.schedule {
            let (label, status) = Self.subscription(title)
            if let status { overrides.insert(status) }
            if showSubscriptions && !label.isEmpty && seen.insert(PublicHolidays.Holiday.key(label)).inserted {
                incoming.append(label)
            }
        }
        // Two feeds can disagree. Never let EventKit's fetch order decide.
        schedule = display.schedule && overrides.count == 1 ? overrides.first : dayType
        let regional = (publicHolidays?.holidays(year: civil.year!, monthDay: md) ?? []).filter {
            seen.isDisjoint(with: $0.aliases)
        }
        let supplied = incoming + regional.map(\.title)
        for item in regional { seen.formUnion(item.aliases) }
        let builtIn = names.filter { key in
            seen.isEmpty || Self.festivalAliases[key]?.isDisjoint(with: seen) != false
        }
        let localNames = builtIn.map { strings.text($0) }
        festivals = supplied + localNames
        // Keep holiday labels legible. Full dates are available in the sidebar
        // and in help, even if both calendars use the same month and day.
        if display.lunar {
            shortAlternate = festivals.isEmpty ? compactLunar : lunarDay
            alternateDate = strings.text("lunar.details", fullLunar)
        } else if let other = display.alternate {
            let format = other.dateStyle
            alternateDate = date.formatted(format.year().month(.wide).day())
            if other.usesGregorianMonths && strings.locale.calendar.usesGregorianMonths {
                shortAlternate = ""
            } else {
                shortAlternate = date.formatted(festivals.isEmpty ? format.month(.abbreviated).day() : format.day())
            }
        } else {
            shortAlternate = ""
            alternateDate = ""
        }
        let captions = incoming + regional.map { $0.caption(in: strings) } + builtIn.map { key in
            if key != "清明节" && Self.terms.contains(key) { return strings.text(key) }
            return strings.text("short." + key)
        }
        if strings.isChinese && captions.first?.first?.isASCII != true {
            compactFestival = Self.compactChinese(captions)
        } else {
            compactFestival = captions.joined(separator: " / ")
        }
        var parts = alternateDate.isEmpty ? [] : [alternateDate]
        parts += incoming
        for item in regional {
            let suffix = item.regions.isEmpty ? "" : " (\(item.regions.joined(separator: ", ")))"
            parts.append(item.title + suffix)
        }
        parts += localNames
        if let schedule { parts.append(strings.text(schedule == .rest ? "schedule.off" : "schedule.work")) }
        details = parts.joined(separator: " · ")
    }

    // Each 15° boundary is one solar term, starting at the March equinox.
    // https://www.hko.gov.hk/en/gts/time/24solarterms.htm
    private static let terms = [
        "春分", "清明节", "谷雨", "立夏", "小满", "芒种", "夏至", "小暑", "大暑", "立秋", "处暑", "白露",
        "秋分", "寒露", "霜降", "立冬", "小雪", "大雪", "冬至", "小寒", "大寒", "立春", "雨水", "惊蛰"
    ]

    private static func solarTerm(_ noon: Date) -> String? {
        func longitude(_ instant: Date) -> Double {
            let t = (instant.timeIntervalSince1970 / 86400 - 10957.5) / 36525
            let rad = Double.pi / 180
            let mean = 280.46646 + t * (36000.76983 + 0.0003032 * t)
            let anomaly = (357.52911 + t * (35999.05029 - 0.0001537 * t)) * rad
            let center = (1.914602 - t * (0.004817 + 0.000014 * t)) * sin(anomaly)
                + (0.019993 - 0.000101 * t) * sin(2 * anomaly) + 0.000289 * sin(3 * anomaly)
            let apparent = mean + center - 0.00569 - 0.00478 * sin((125.04 - 1934.136 * t) * rad)
            return apparent - floor(apparent / 360) * 360
        }
        let before = Int(longitude(noon.addingTimeInterval(-43200)) / 15)
        let after = Int(longitude(noon.addingTimeInterval(43200)) / 15)
        return before == after ? nil : terms[after % terms.count]
    }

    // State Council annual notices, linked in README. Never extrapolate makeup days.
    private static func schedule(year: Int, md: Int) -> Schedule? {
        switch (year, md) {
        case (2025, 101), (2025, 128...204), (2025, 404...406), (2025, 501...505),
             (2025, 531...602), (2025, 1001...1008),
             (2026, 101...103), (2026, 215...223), (2026, 404...406), (2026, 501...505),
             (2026, 619...621), (2026, 925...927), (2026, 1001...1007),
             (2027, 101...103), (2027, 205...213), (2027, 403...405), (2027, 501...505),
             (2027, 609), (2027, 915), (2027, 1001...1007):
            return .rest
        case (2025, 126), (2025, 208), (2025, 427), (2025, 928), (2025, 1011),
             (2026, 104), (2026, 214), (2026, 228), (2026, 509), (2026, 920), (2026, 1010),
             (2027, 131), (2027, 214), (2027, 508), (2027, 926), (2027, 1009):
            return .work
        default: return nil
        }
    }
}
