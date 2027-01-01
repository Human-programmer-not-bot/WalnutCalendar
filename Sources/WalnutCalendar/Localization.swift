import Foundation

extension Bundle {
    // Native SwiftPM looks beside the executable. The packaged app embeds
    // the same resource bundle under Contents/Resources.
    static let walnut = Bundle.main.url(forResource: "WalnutCalendar_WalnutCalendar", withExtension: "bundle")
        .flatMap(Bundle.init(url:)) ?? Bundle.module
}

enum AppLanguage: String, CaseIterable, Codable {
    case system, simplifiedChinese = "zh-Hans", traditionalChinese = "zh-Hant"
    case english = "en", japanese = "ja", korean = "ko", thai = "th", french = "fr"
    case german = "de", spanish = "es", portuguese = "pt", italian = "it"

    // Endonyms keep the picker usable after accidentally choosing an unfamiliar language.
    func name(in strings: L10n) -> String {
        switch self {
        case .system: strings.text("language.system")
        case .simplifiedChinese: "简体中文"
        case .traditionalChinese: "繁體中文"
        case .english: "English"
        case .japanese: "日本語"
        case .korean: "한국어"
        case .thai: "ไทย"
        case .french: "Français"
        case .german: "Deutsch"
        case .spanish: "Español"
        case .portuguese: "Português"
        case .italian: "Italiano"
        }
    }

    var strings: L10n {
        self == .system ? .system : L10n(language: rawValue)
    }
}

protocol CalendarMessage: LocalizedError {
    var messageKey: String { get }
}

extension CalendarMessage {
    var errorDescription: String? { L10n.system.text(messageKey) }
}

struct L10n {
    static var systemLanguage: String { Bundle.walnut.preferredLocalizations.first ?? "en" }
    static var system: L10n { L10n(language: systemLanguage) }
    private let bundle: Bundle
    let languageCode: String
    let locale: Locale
    let isChinese: Bool

    init(language: String, locale: Locale = .current, region: String? = nil, clock: ClockFormat = .automatic,
         calendar: Calendar.Identifier = .gregorian) {
        let resources = Bundle.walnut
        let name = resources.localizations.first { $0.lowercased() == language.lowercased() } ?? "en"
        languageCode = AppLanguage.allCases.first { $0.rawValue.lowercased() == name.lowercased() }?.rawValue ?? "en"
        bundle = resources.url(forResource: name, withExtension: "lproj").flatMap(Bundle.init(url:)) ?? resources
        isChinese = name.hasPrefix("zh")
        // Preserve regional date and clock preferences even when the interface
        // falls back to English on a Mac with a different primary language.
        var components = Locale.Components(locale: locale)
        components.languageComponents = Locale.Language.Components(identifier: name)
        components.languageComponents.region = region.map { Locale.Region($0) } ?? locale.region
        components.region = nil
        components.calendar = calendar
        if region != nil { components.firstDayOfWeek = nil }
        switch clock {
        case .automatic: components.hourCycle = region == nil ? locale.hourCycle : nil
        case .twelveHour: components.hourCycle = .oneToTwelve
        case .twentyFourHour: components.hourCycle = .zeroToTwentyThree
        }
        // A Chinese system locale can use a different script from the selected one.
        let language = Locale.Language(identifier: name)
        let matches = locale.language.languageCode == language.languageCode && locale.language.script == language.script
        let preserveSystem = matches && region == nil && clock == .automatic && locale.calendar.identifier == calendar
        self.locale = preserveSystem ? locale : Locale(components: components)
    }

    func text(_ key: String, _ arguments: CVarArg...) -> String {
        let template = bundle.localizedString(forKey: key, value: nil, table: nil)
        return arguments.isEmpty ? template : String(format: template, locale: locale, arguments: arguments)
    }

    func message(for error: Error) -> String {
        guard let message = error as? CalendarMessage else { return error.localizedDescription }
        return text(message.messageKey)
    }

    func date(_ date: Date, style: Date.FormatStyle.DateStyle, time: Date.FormatStyle.TimeStyle = .omitted) -> String {
        if locale.calendar.identifier == .chinese && !isChinese && style != .omitted {
            let day = fullDate(date, calendar: locale.calendar)
            if time == .omitted { return day }
            return day + " " + date.formatted(Date.FormatStyle(date: .omitted, time: time, locale: locale, calendar: locale.calendar))
        }
        return date.formatted(Date.FormatStyle(date: style, time: time, locale: locale, calendar: locale.calendar))
    }

    func weekdays(firstWeekday: Int) -> [String] {
        var calendar = Calendar.gregorian
        calendar.locale = locale
        let compact = isChinese || locale.language.languageCode == "th"
        let names = compact ? calendar.veryShortStandaloneWeekdaySymbols : calendar.shortStandaloneWeekdaySymbols
        return (0..<7).map { names[($0 + firstWeekday - 1) % 7] }
    }

    func eventCount(_ count: Int) -> String {
        let singular = count == 1 || (count == 0 && locale.language.languageCode == "fr")
        return text(singular ? "events.one" : "events.other", count)
    }
}
