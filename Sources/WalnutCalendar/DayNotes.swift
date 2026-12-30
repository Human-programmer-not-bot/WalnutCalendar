import Foundation

struct DayNotes {
    enum Schedule: String { case rest = "休", work = "班" }

    let lunar: String
    let shortLunar: String
    let festivals: [String]
    let schedule: Schedule?

    var compactFestival: String {
        let label = festivals.count > 1
            ? festivals.map { $0.hasSuffix("节") ? String($0.dropLast()) : $0 }.joined()
            : festivals.first ?? ""
        return label.count > 4 ? String(label.prefix(3)) + "…" : label
    }

    var details: String {
        var parts = (lunar.isEmpty ? [] : ["农历" + lunar]) + festivals
        if let schedule { parts.append(schedule == .rest ? "放假" : "补班") }
        return parts.joined(separator: " · ")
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

    private static let months = ["正","二","三","四","五","六","七","八","九","十","冬","腊"]
    private static let days = [
        "初一","初二","初三","初四","初五","初六","初七","初八","初九","初十",
        "十一","十二","十三","十四","十五","十六","十七","十八","十九","二十",
        "廿一","廿二","廿三","廿四","廿五","廿六","廿七","廿八","廿九","三十"
    ]
    private static let solarFestivals = [
        101: "元旦", 214: "情人节", 308: "妇女节", 312: "植树节", 501: "劳动节",
        504: "青年节", 601: "儿童节", 701: "建党节", 801: "建军节", 910: "教师节",
        1001: "国庆节", 1224: "平安夜", 1225: "圣诞节"
    ]
    private static let lunarFestivals = [
        101: "春节", 115: "元宵节", 202: "龙抬头", 505: "端午节", 707: "七夕",
        715: "中元节", 815: "中秋节", 909: "重阳节", 1208: "腊八节"
    ]

    private static let workMarkers = ["调休补班", "调休上班", "补班", "上班", "调班", "（班）", "(班)", "[班]"]
    private static let restMarkers = ["放假调休", "放假", "休假", "（休）", "(休)", "[休]"]
    private static let separators = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "·-—:："))

    init(_ date: Date, calendar: Calendar = .gregorian, subscribed: [String] = [],
         display: CalendarDisplay = CalendarDisplay()) {
        var civil = calendar.dateComponents([.year, .month, .day], from: date)
        let md = civil.month! * 100 + civil.day!
        var dayType = display.schedule ? Self.schedule(year: civil.year!, md: md) : nil
        var names: [String] = []
        var monthName = "", dayName = ""
        if display.lunar || display.festivals {
            civil.hour = 12
            let noon = Self.china.date(from: civil)!
            let parts = Self.chinese.dateComponents([.month, .day, .isLeapMonth], from: noon)
            let month = parts.month!, day = parts.day!
            let leap = parts.isLeapMonth == true
            if display.lunar {
                monthName = (leap ? "闰" : "") + Self.months[month - 1] + "月"
                dayName = Self.days[day - 1]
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
                if (403...406).contains(md), Self.isQingming(noon) { names.append("清明节") }
            }
        }
        lunar = monthName + dayName
        // A subscription can supply newer dates. Only explicit labels change work status.
        var incoming: [String] = []
        for title in subscribed where display.festivals || display.schedule {
            var label = title.trimmingCharacters(in: .whitespacesAndNewlines)
            if label == "班" || label == "休" {
                dayType = label == "班" ? .work : .rest
                continue
            }
            // Keep the festival name, but render its work status only through the badge.
            for marker in Self.workMarkers where label.contains(marker) {
                dayType = .work
                label = label.replacingOccurrences(of: marker, with: "")
            }
            for marker in Self.restMarkers where label.contains(marker) {
                dayType = .rest
                label = label.replacingOccurrences(of: marker, with: "")
            }
            for empty in ["（）", "()", "[]"] where label.contains(empty) {
                label = label.replacingOccurrences(of: empty, with: "")
            }
            label = label.trimmingCharacters(in: Self.separators)
            if !label.isEmpty && !incoming.contains(label) { incoming.append(label) }
        }
        schedule = display.schedule ? dayType : nil
        if !incoming.isEmpty {
            names = incoming + names.filter { name in
                !incoming.contains { $0.contains(name) || name.contains($0) }
            }
        }
        festivals = display.festivals ? names : []
        shortLunar = dayName == "初一" && festivals.isEmpty ? monthName : dayName
    }

    // Qingming begins when the Sun's apparent ecliptic longitude passes 15°.
    // Compare successive midnights in UTC+8 using the low-order solar ephemeris.
    private static func isQingming(_ noon: Date) -> Bool {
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
        return longitude(noon.addingTimeInterval(-43200)) <= 15 && longitude(noon.addingTimeInterval(43200)) > 15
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
