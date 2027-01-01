import Foundation

enum ClockFormat: String, Codable, CaseIterable {
    case automatic, twelveHour, twentyFourHour
}

struct CalendarDisplay: Codable, Equatable {
    // Missing flags follow the region. Existing v1 booleans remain explicit choices.
    var primaryCalendar: CalendarSystem?
    var alternateCalendar: AlternateCalendar = .automatic
    var festivals: Bool?
    var schedule: Bool?
    var eventDots = true
    var sidebar = true
    var menuBar = true
    var language: AppLanguage = .system
    var region: String?
    var firstWeekday: Int?
    var clock: ClockFormat = .automatic
    var subscribedHolidays = true
    var localHolidays = true
    var holidayRegions: Set<String> = []

    mutating func resetRegionalOverrides() {
        firstWeekday = nil
        clock = .automatic
        primaryCalendar = nil
        alternateCalendar = .automatic
        festivals = nil
        schedule = nil
        localHolidays = true
    }
}

// Decode each preference independently so one invalid field cannot reset the others.
extension CalendarDisplay {
    private enum LegacyKey: CodingKey { case lunar }

    init(from decoder: Decoder) throws {
        self.init()
        let values = try decoder.container(keyedBy: CodingKeys.self)
        primaryCalendar = try? values.decode(CalendarSystem.self, forKey: .primaryCalendar)
        if let choice = try? values.decode(AlternateCalendar.self, forKey: .alternateCalendar) {
            alternateCalendar = choice
        } else if let lunar = try? decoder.container(keyedBy: LegacyKey.self).decode(Bool.self, forKey: .lunar) {
            alternateCalendar = lunar ? .calendar(.chinese) : .off
        }
        festivals = try? values.decode(Bool.self, forKey: .festivals)
        schedule = try? values.decode(Bool.self, forKey: .schedule)
        eventDots = (try? values.decode(Bool.self, forKey: .eventDots)) ?? eventDots
        sidebar = (try? values.decode(Bool.self, forKey: .sidebar)) ?? sidebar
        menuBar = (try? values.decode(Bool.self, forKey: .menuBar)) ?? menuBar
        language = (try? values.decode(AppLanguage.self, forKey: .language)) ?? .system
        if let value = try? values.decode(String.self, forKey: .region),
           CalendarConfiguration.regionCodes.contains(value) { region = value }
        if let day = try? values.decode(Int.self, forKey: .firstWeekday), (1...7).contains(day) {
            firstWeekday = day
        }
        clock = (try? values.decode(ClockFormat.self, forKey: .clock)) ?? .automatic
        // Before regional settings, the festivals switch also hid subscribed titles.
        subscribedHolidays = (try? values.decode(Bool.self, forKey: .subscribedHolidays)) ?? (festivals ?? true)
        localHolidays = (try? values.decode(Bool.self, forKey: .localHolidays)) ?? true
        if let codes = try? values.decode(Set<String>.self, forKey: .holidayRegions) {
            holidayRegions = codes.filter { PublicHolidays.catalog[$0] != nil }
        }
    }
}

struct DayAnnotations {
    var alternate: Calendar? = Calendar(identifier: .chinese)
    var lunar: Bool { alternate?.identifier == .chinese }
    var festivals = true
    var schedule = true
}

struct CalendarConfiguration {
    static let regionCodes = Locale.Region.isoRegions.map(\.identifier).filter {
        $0.count == 2 && !["EU", "EZ", "UN", "QO"].contains($0)
    }

    let region: String
    let calendar: Calendar
    let civilCalendar: Calendar
    let defaultPrimary: CalendarSystem
    let primary: CalendarSystem
    let defaultAlternate: CalendarSystem?
    let strings: L10n
    let annotations: DayAnnotations
    let defaultFirstWeekday: Int
    let defaultClock: ClockFormat
    let defaultAnnotations: DayAnnotations
    let publicHolidays: PublicHolidays

    func alternateYear(on date: Date) -> String? {
        guard let alternate = annotations.alternate,
              calendar.usesGregorianMonths && alternate.usesGregorianMonths else { return nil }
        return date.formatted(alternate.dateStyle.year())
    }

    init(display: CalendarDisplay, system: Locale = .current, timeZone: TimeZone = .current) {
        let code = display.region ?? system.region?.identifier ?? "001"
        region = code
        let mainland = code == "CN"

        // Resolve conventions before applying the UI language. Region changes
        // affect presentation only, never the time zone or event timestamps.
        let conventions = display.region.map { Locale(identifier: "en_" + $0) } ?? system
        defaultPrimary = .matching(conventions.calendar.identifier)
        let main = display.primaryCalendar ?? defaultPrimary
        primary = main
        let first = display.region == "CN" ? 2 : conventions.calendar.firstWeekday
        defaultFirstWeekday = first
        let cycle = conventions.hourCycle
        defaultClock = cycle == .oneToTwelve || cycle == .zeroToEleven ? .twelveHour : .twentyFourHour
        let language = display.language == .system ? L10n.systemLanguage : display.language.rawValue
        let useRegionClock = display.region != nil && display.clock == .automatic
        strings = L10n(language: language, locale: system, region: display.region,
                       clock: useRegionClock ? defaultClock : display.clock, calendar: main.identifier)
        publicHolidays = PublicHolidays(display: display, region: code, language: strings.languageCode)
        civilCalendar = CalendarSystem.gregorian.calendar(in: strings.locale, timeZone: timeZone)
        var grid = main.calendar(in: strings.locale, timeZone: timeZone)
        grid.firstWeekday = display.firstWeekday ?? first
        calendar = grid

        let chineseRegion = ["CN", "HK", "MO", "TW"].contains(code)
        defaultAlternate = main != .gregorian ? .gregorian : (chineseRegion ? .chinese : nil)
        let automatic = defaultAlternate?.calendar(in: strings.locale, timeZone: timeZone)
        let alternate: Calendar?
        switch display.alternateCalendar {
        case .automatic: alternate = automatic
        case .off: alternate = nil
        case .calendar(let choice): alternate = choice == main ? nil : choice.calendar(in: strings.locale, timeZone: timeZone)
        }
        defaultAnnotations = DayAnnotations(alternate: automatic, festivals: mainland, schedule: mainland)
        annotations = DayAnnotations(alternate: alternate, festivals: display.festivals ?? mainland,
                                     schedule: display.schedule ?? mainland)
    }
}
