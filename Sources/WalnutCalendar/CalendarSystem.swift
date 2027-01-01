import Foundation

/// Stable preference keys, independent of Foundation's localized calendar names.
enum CalendarSystem: String, Codable, CaseIterable {
    case gregorian, chinese, buddhist, japanese, republicOfChina
    case hebrew, islamicCivil, islamicUmmAlQura, persian, indian

    var identifier: Calendar.Identifier {
        switch self {
        case .gregorian: .gregorian
        case .chinese: .chinese
        case .buddhist: .buddhist
        case .japanese: .japanese
        case .republicOfChina: .republicOfChina
        case .hebrew: .hebrew
        case .islamicCivil: .islamicCivil
        case .islamicUmmAlQura: .islamicUmmAlQura
        case .persian: .persian
        case .indian: .indian
        }
    }

    static func matching(_ identifier: Calendar.Identifier) -> Self {
        allCases.first { $0.identifier == identifier } ?? .gregorian
    }

    func name(in strings: L10n) -> String {
        if self == .chinese { return strings.text("display.lunar") }
        return strings.locale.localizedString(for: identifier) ?? rawValue
    }

    func calendar(in locale: Locale, timeZone: TimeZone = .current) -> Calendar {
        var components = Locale.Components(locale: locale)
        components.calendar = identifier
        var calendar = Calendar(identifier: identifier)
        calendar.locale = Locale(components: components)
        calendar.timeZone = timeZone
        return calendar
    }
}

enum AlternateCalendar: Codable, Hashable {
    case automatic
    case off
    case calendar(CalendarSystem)
}

extension Calendar {
    /// Calendars differing only in year and era need a second year in the
    /// heading, not 35 identical day numbers under the primary ones.
    var usesGregorianMonths: Bool {
        switch identifier {
        case .gregorian, .buddhist, .japanese, .republicOfChina: true
        default: false
        }
    }

    var dateStyle: Date.FormatStyle {
        Date.FormatStyle(locale: locale ?? .current, calendar: self, timeZone: timeZone)
    }
}
