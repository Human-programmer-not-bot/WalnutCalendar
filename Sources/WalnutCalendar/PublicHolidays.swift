import Foundation

/// The catalog uses civil dates (YYYYMMDD). A holiday never moves when the
/// device changes time zone. Only the selected calendars get a day index.
struct PublicHolidays {
    struct Entry: Decodable {
        let names: [String: String]
        let days: [Int]
    }

    static let catalog: [String: [Entry]] = {
        guard let url = Bundle.walnut.url(forResource: "PublicHolidays", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let entries = try? JSONDecoder().decode([String: [Entry]].self, from: data)
        else { return [:] }
        return entries
    }()

    static func available(_ region: String, in year: Int) -> Bool {
        catalog[region]?.contains { $0.days.contains { $0 / 10000 == year } } == true
    }

    struct Holiday {
        let title: String
        let key: String
        let observed: Bool
        var aliases: Set<String>
        var regions: [String]

        func caption(in strings: L10n) -> String {
            if observed { return strings.text("holidays.observed") }
            guard strings.languageCode == "en" else { return title }
            switch title {
            case "Independence Day": return "Indep. Day"
            case "Martin Luther King Jr. Day": return "MLK Day"
            case "Juneteenth National Independence Day": return "Juneteenth"
            case "Thanksgiving Day": return "Thanksgiving"
            default: return title
            }
        }

        static func key(_ name: String) -> String {
            name.folding(options: [.widthInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX"))
                .replacingOccurrences(of: "’", with: "'")
                .split(whereSeparator: \.isWhitespace).joined(separator: " ")
        }
    }

    private var byDay: [Int: [Holiday]] = [:]
    let regions: [String]
    private let requested: [String]

    init(display: CalendarDisplay, region: String, language: String) {
        var codes = display.holidayRegions.sorted()
        if display.localHolidays && region != "CN" {
            codes.removeAll { $0 == region }
            codes.insert(region, at: 0)
        }
        requested = codes
        regions = codes.filter { Self.catalog[$0] != nil }
        for code in regions {
            for entry in Self.catalog[code] ?? [] {
                guard let names = entry.names[language] ?? entry.names["en"] else { continue }
                let titles = names.components(separatedBy: "; ")
                // Translations of simultaneous holidays may have a different
                // ordering. Only match aliases across languages for singletons.
                for title in titles {
                    let aliases = titles.count == 1 ? Set(entry.names.values.map(Holiday.key)) : [Holiday.key(title)]
                    let showRegion = regions.count > 1 || code != region
                    let observed = titles.count == 1 && entry.names["en"].map {
                        $0.hasSuffix(" (observed)") || $0.hasSuffix(" (in lieu)") || $0.hasPrefix("Alternative holiday for ")
                    } == true
                    let key = Holiday.key(title)
                    let holiday = Holiday(title: title, key: key, observed: observed, aliases: aliases, regions: showRegion ? [code] : [])
                    for day in entry.days {
                        if let index = byDay[day]?.firstIndex(where: { $0.key == key }) {
                            if byDay[day]?[index].regions.last != code && showRegion {
                                byDay[day]?[index].regions.append(code)
                            }
                            byDay[day]?[index].aliases.formUnion(aliases)
                        } else {
                            byDay[day, default: []].append(holiday)
                        }
                    }
                }
            }
        }
    }

    func holidays(year: Int, monthDay: Int) -> [Holiday] {
        byDay[year * 10000 + monthDay] ?? []
    }

    // A displayed month can straddle two Gregorian data years.
    func missingCoverage(in interval: DateInterval, civil: Calendar) -> [(year: Int, codes: [String])] {
        let first = civil.component(.year, from: interval.start)
        let last = civil.component(.year, from: interval.end.addingTimeInterval(-1))
        return (first...max(first, last)).compactMap { year in
            let missing = requested.filter { !Self.available($0, in: year) }
            return missing.isEmpty ? nil : (year, missing)
        }
    }
}
