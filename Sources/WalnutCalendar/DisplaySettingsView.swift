import SwiftUI

private enum SettingsInk {
    static let bronze = Color(rgb: 0x895632)
    static let secondary = Color(rgb: 0x795e4b)
    static let rule = Color(rgb: 0xa47649).opacity(0.32)
}

struct DisplaySettingsView: View {
    @ObservedObject var model: CalendarModel
    private enum Page { case settings, region, holidays, primary, alternate }
    @State private var page = Page.settings
    @State private var listHeight: CGFloat = 440
    @State private var panelHeight: CGFloat = 540
    private var strings: L10n { model.strings }

    var body: some View {
        Group {
            switch page {
            case .settings:
                settings.onGeometryChange(for: CGFloat.self) { $0.size.height } action: { panelHeight = $0 }
            case .primary, .alternate:
                CalendarChooser(model: model, primary: page == .primary) { page = .settings }
                    .frame(height: panelHeight)
            case .region, .holidays:
                RegionChooser(model: model, holidays: page == .holidays) { page = .settings }
                    .frame(height: panelHeight)
            }
        }
        .font(.system(size: 14))
        .foregroundStyle(Color.ink)
        .tint(Color.cinnabar)
        .frame(width: 392)
        .background { PaperSurface().ignoresSafeArea() }
        .environment(\.colorScheme, .light)
    }

    private var settings: some View {
        VStack(spacing: 0) {
            header
            SettingsRule()
            ScrollView {
                VStack(spacing: 0) {
                    SettingsSwitch(title: strings.text("display.sidebar"), icon: "sidebar.right",
                                   isOn: $model.display.sidebar)
                    SettingsSwitch(title: strings.text("display.dots"), icon: "ellipsis",
                                   isOn: $model.display.eventDots)
                    SettingsSwitch(title: strings.text("display.menuBar"), icon: "menubar.rectangle",
                                   isOn: $model.display.menuBar)
                    divider
                    regionalSettings
                    divider
                    holidaySettings
                    Button { model.display.resetRegionalOverrides() } label: {
                        Label(strings.text("region.reset"), systemImage: "arrow.counterclockwise")
                            .font(.system(size: 12))
                            .foregroundStyle(SettingsInk.secondary)
                    }
                    .buttonStyle(SettingsRowStyle())
                    .padding(.top, 3)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { listHeight = $0 }
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(height: min(listHeight, 492))
            SettingsRule()
            Button(action: model.openSources) {
                HStack(spacing: 10) {
                    SettingsLabel(title: strings.text("sources.title"),
                                  icon: model.syncError == nil ? "arrow.triangle.2.circlepath" : "exclamationmark.triangle.fill",
                                  tint: model.syncError == nil ? SettingsInk.bronze : .cinnabar)
                    Spacer()
                    Text("⌘,").font(.system(size: 13)).foregroundStyle(SettingsInk.secondary)
                        .accessibilityHidden(true)
                    SettingsChevron()
                }
            }
            .buttonStyle(SettingsRowStyle())
            .help(model.syncError ?? strings.text("help.sources"))
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(SettingsInk.bronze.opacity(0.05))
        }
    }

    private var header: some View {
        let date = model.page.selected ?? model.page.month
        let calendar = model.configuration.calendar
        return HStack(spacing: 12) {
            CalendarLeaf(day: calendar.component(.day, from: date))
            VStack(alignment: .leading, spacing: 2) {
                Text(strings.text("calendar.settings")).font(.song(20).weight(.semibold))
                    .accessibilityAddTraits(.isHeader)
                Text(strings.fullDate(date, calendar: calendar))
                    .font(.system(size: 12)).foregroundStyle(SettingsInk.secondary)
            }
            .lineLimit(2)
            Spacer(minLength: 0)
            Button(strings.text("done")) { model.showDisplaySettings = false }
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Color.cinnabar)
                .buttonStyle(SettingsRowStyle())
                .fixedSize()
        }
        .padding(.leading, 20).padding(.trailing, 10).padding(.vertical, 12)
    }

    @ViewBuilder private var regionalSettings: some View {
        let config = model.configuration
        let region = strings.locale.localizedString(forRegionCode: config.region) ?? config.region
        let weekdays = config.calendar.standaloneWeekdaySymbols
        picker("display.language", icon: "character.bubble", $model.display.language,
               options: AppLanguage.allCases) { language in
            language.name(in: strings)
        }
        navigation("region.title", icon: "globe",
                   model.display.region == nil ? strings.text("region.autoValue", region) : region, .region)
        navigation("calendar.primary", icon: "calendar", primarySummary, .primary)
        navigation("calendar.alternate", icon: "square.on.square", alternateSummary, .alternate)

        picker("region.weekStart", icon: "calendar.day.timeline.left", $model.display.firstWeekday,
               options: [nil] + (1...7).map(Optional.some)) { day in
            day.map { weekdays[$0 - 1] } ?? strings.text("region.autoValue", weekdays[config.defaultFirstWeekday - 1])
        }
        picker("region.clock", icon: "clock", $model.display.clock, options: ClockFormat.allCases) { clock in
            let format = clock == .automatic ? config.defaultClock : clock
            let name = strings.text(format == .twelveHour ? "region.12" : "region.24")
            return clock == .automatic ? strings.text("region.autoValue", name) : name
        }
    }

    @ViewBuilder private var holidaySettings: some View {
        let defaults = model.configuration.defaultAnnotations
        navigation(model.configuration.region == "CN" ? "holidays.other" : "holidays.title",
                   icon: "flag", holidaySummary, .holidays)
        annotation("display.festivals", icon: "sun.max", $model.display.festivals, automatic: defaults.festivals)
        if defaults.schedule || model.display.schedule != nil || model.display.festivals == true {
            annotation("display.schedule", icon: "briefcase", $model.display.schedule, automatic: defaults.schedule)
        }
        if !model.preferences.holidays.isEmpty {
            SettingsSwitch(title: strings.text("sources.subscriptions"), icon: "calendar.badge.plus",
                           isOn: $model.display.subscribedHolidays)
        }
    }

    private var primarySummary: String {
        let label = model.configuration.primary.name(in: strings)
        return model.display.primaryCalendar == nil ? strings.text("region.autoValue", label) : label
    }

    private var alternateSummary: String {
        let label = model.configuration.annotations.alternate.map {
            CalendarSystem.matching($0.identifier).name(in: strings)
        } ?? strings.text("region.off")
        return model.display.alternateCalendar == .automatic ? strings.text("region.autoValue", label) : label
    }

    private var holidaySummary: String {
        let config = model.configuration
        let codes = config.publicHolidays.regions
        guard let first = codes.first else { return strings.text("region.off") }
        let automatic = model.display.localHolidays && first == config.region
        let label = automatic ? strings.text("region.autoValue", first) : first
        return codes.count == 1 ? label : "\(label) +\(codes.count - 1)"
    }

    private func navigation(_ key: String, icon: String, _ value: String, _ target: Page) -> some View {
        Button { page = target } label: {
            SettingsValue(title: strings.text(key), icon: icon, summary: value)
        }
        .buttonStyle(SettingsRowStyle())
    }

    private var divider: some View {
        SettingsRule().padding(.horizontal, 10).padding(.vertical, 6)
    }

    private func annotation(_ key: String, icon: String, _ value: Binding<Bool?>, automatic: Bool) -> some View {
        picker(key, icon: icon, value, options: [nil, true, false]) { choice in
            let status = strings.text((choice ?? automatic) ? "region.on" : "region.off")
            return choice == nil ? strings.text("region.autoValue", status) : status
        }
    }

    private func picker<Value: Hashable>(_ key: String, icon: String, _ value: Binding<Value>,
                                         options: [Value], label: @escaping (Value) -> String) -> some View {
        let title = strings.text(key)
        let summary = label(value.wrappedValue)
        return Menu {
            Picker(title, selection: value) {
                ForEach(options, id: \.self) { option in Text(label(option)).tag(option) }
            }
            .pickerStyle(.inline).labelsHidden()
        } label: {
            SettingsValue(title: title, icon: icon, summary: summary, menu: true)
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .buttonStyle(SettingsRowStyle())
        .accessibilityLabel(title)
        .accessibilityValue(summary)
    }
}

private struct CalendarLeaf: View {
    let day: Int

    var body: some View {
        let paper = RoundedRectangle(cornerRadius: 6, style: .continuous)
        VStack(spacing: 0) {
            Color.cinnabar.frame(height: 9)
            Text(String(day)).font(.numeral(23).weight(.medium))
                .frame(maxHeight: .infinity)
        }
        .frame(width: 36, height: 37)
        .background(Color(rgb: 0xfffcf5))
        .clipShape(paper)
        .overlay(paper.strokeBorder(Color.ink.opacity(0.2), lineWidth: 0.6))
        .overlay(alignment: .top) {
            HStack(spacing: 15) {
                ForEach(0..<2) { _ in
                    Capsule().fill(Color.gold).frame(width: 3, height: 7)
                        .overlay(Capsule().strokeBorder(Color.ink.opacity(0.6), lineWidth: 0.6))
                }
            }
            .offset(y: -2)
        }
        .compositingGroup()
        .shadow(color: .ink.opacity(0.22), radius: 1, y: 1)
        .accessibilityHidden(true)
    }
}

private struct SettingsRule: View {
    var body: some View {
        SettingsInk.rule.frame(height: 0.5).accessibilityHidden(true)
    }
}

private struct SettingsLabel: View {
    let title: String
    let icon: String
    var tint = SettingsInk.bronze

    var body: some View {
        HStack(spacing: 11) {
            Image(systemName: icon)
                .font(.system(size: 15))
                .foregroundStyle(tint)
                .frame(width: 18)
                .accessibilityHidden(true)
            Text(title).multilineTextAlignment(.leading)
        }
    }
}

private struct SettingsChevron: View {
    var menu = false

    var body: some View {
        Image(systemName: menu ? "chevron.up.chevron.down" : "chevron.right")
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(SettingsInk.secondary.opacity(0.85))
            .frame(width: 12).accessibilityHidden(true)
    }
}

private struct SettingsValue: View {
    let title: String
    let icon: String
    let summary: String
    var menu = false

    var body: some View {
        HStack(spacing: 8) {
            SettingsLabel(title: title, icon: icon)
            Spacer(minLength: 0)
            Text(summary)
                .font(.system(size: 13))
                .multilineTextAlignment(.trailing)
                .foregroundStyle(SettingsInk.secondary)
            SettingsChevron(menu: menu)
        }
        .lineLimit(2).minimumScaleFactor(0.9)
        .fixedSize(horizontal: false, vertical: true)
    }
}

private struct SettingsSwitch: View {
    let title: String
    let icon: String
    @Binding var isOn: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button { isOn.toggle() } label: {
            HStack {
                SettingsLabel(title: title, icon: icon)
                Spacer()
                Capsule()
                    .fill(isOn ? Color.cinnabar : Color(rgb: 0xb7aa99))
                    .frame(width: 32, height: 18)
                    .overlay(Capsule().strokeBorder(Color.ink.opacity(0.14), lineWidth: 0.7))
                    .overlay(alignment: isOn ? .trailing : .leading) {
                        Circle().fill(Color(rgb: 0xfffdf7))
                            .shadow(color: .ink.opacity(0.32), radius: 1, y: 0.6)
                            .padding(2)
                    }
                    .animation(reduceMotion ? nil : .snappy(duration: 0.18), value: isOn)
            }
        }
        .buttonStyle(SettingsRowStyle())
        .accessibilityRepresentation { Toggle(title, isOn: $isOn).toggleStyle(.switch) }
    }
}

private struct SettingsRowStyle: ButtonStyle {
    @State private var hovering = false
    var selected = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(.horizontal, 10).padding(.vertical, 4)
            .frame(minHeight: 34)
            .contentShape(Rectangle())
            .background {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(selected ? Color.cinnabar : SettingsInk.bronze)
                    .opacity(configuration.isPressed ? 0.16 : hovering ? 0.1 : selected ? 0.07 : 0)
                    .animation(.easeOut(duration: 0.12), value: hovering)
            }
            .onHover { hovering = $0 }
    }
}

private struct ChooserHeader: View {
    let title: String
    let close: () -> Void

    var body: some View {
        Button(action: close) {
            HStack(spacing: 10) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Color.cinnabar)
                Text(title).font(.song(19).weight(.semibold))
                Spacer()
            }
        }
        .buttonStyle(SettingsRowStyle())
        .padding(10)
        SettingsRule()
    }
}

private struct CalendarChooser: View {
    @ObservedObject var model: CalendarModel
    let primary: Bool
    let close: () -> Void
    private var strings: L10n { model.strings }
    private var config: CalendarConfiguration { model.configuration }

    var body: some View {
        let automatic = primary ? config.defaultPrimary : config.defaultAlternate
        let name = automatic?.name(in: strings) ?? strings.text("region.off")
        let isAuto = primary ? model.display.primaryCalendar == nil : model.display.alternateCalendar == .automatic
        VStack(spacing: 0) {
            ChooserHeader(title: strings.text(primary ? "calendar.primary" : "calendar.alternate"), close: close)
            ScrollView {
                VStack(spacing: 0) {
                    choice(strings.text("region.autoValue", name), selected: isAuto) {
                        if primary { model.display.primaryCalendar = nil }
                        else { model.display.alternateCalendar = .automatic }
                    }
                    if !primary {
                        choice(strings.text("region.off"), selected: !isAuto && config.annotations.alternate == nil) {
                            model.display.alternateCalendar = .off
                        }
                    }
                    SettingsRule().padding(.vertical, 7).padding(.horizontal, 10)
                    ForEach(CalendarSystem.allCases, id: \.self) { system in
                        if primary || system != config.primary {
                            let selected = primary ? model.display.primaryCalendar == system :
                                model.display.alternateCalendar == .calendar(system)
                            let calendar = system.calendar(in: strings.locale)
                            let date = model.page.selected ?? model.page.month
                            let preview = strings.fullDate(date, calendar: calendar)
                            choice(system.name(in: strings), selected: selected, preview: preview) {
                                if primary { model.display.primaryCalendar = system }
                                else { model.display.alternateCalendar = .calendar(system) }
                            }
                        }
                    }
                }.padding(10)
            }
        }
        .onExitCommand(perform: close)
    }

    private func choice(_ title: String, selected: Bool, preview: String? = nil,
                        action: @escaping () -> Void) -> some View {
        Button { action(); close() } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).fontWeight(selected ? .semibold : .regular)
                    if let preview { Text(preview).font(.system(size: 12)).foregroundStyle(SettingsInk.secondary) }
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.vertical, 1)
                Spacer()
                if selected { Image(systemName: "checkmark").foregroundStyle(Color.cinnabar) }
            }
        }
        .buttonStyle(SettingsRowStyle(selected: selected))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct RegionChooser: View {
    @ObservedObject var model: CalendarModel
    let holidays: Bool
    private var strings: L10n { model.strings }
    let close: () -> Void
    @State private var search = ""
    @FocusState private var searching: Bool
    @State private var regions: [(code: String, name: String)] = []

    var body: some View {
        VStack(spacing: 0) {
            ChooserHeader(title: strings.text(holidays ? "holidays.title" : "region.title"), close: close)
            searchField
            if holidays {
                let region = model.configuration.region
                let config = model.configuration
                if region != "CN" {
                    SettingsSwitch(title: strings.text("holidays.follow", region), icon: "globe",
                                   isOn: $model.display.localHolidays)
                        .padding(.horizontal, 10)
                }
                let missing = config.publicHolidays.missingCoverage(in: model.page.interval, civil: config.civilCalendar)
                ForEach(missing, id: \.year) { item in
                    Text(strings.text("holidays.unavailable", item.codes.joined(separator: ", "), String(item.year)))
                        .lineLimit(2).font(.caption).foregroundStyle(Color.cinnabar)
                        .padding(.horizontal, 20)
                }
                Text(strings.text("holidays.pinned")).font(.system(size: 12, weight: .medium))
                    .foregroundStyle(SettingsInk.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 20).padding(.top, 8)
            } else {
                choice(nil, name: strings.text("language.system")).padding(.horizontal, 10)
            }
            SettingsRule().padding(.horizontal, 20).padding(.top, 8)
            let results = regions.filter(matches)
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(results, id: \.code) { item in
                        choice(item.code, name: item.name)
                    }
                }.padding(10)
            }
            .id(search)
            .overlay {
                if results.isEmpty && !search.isEmpty {
                    Text(strings.text("region.empty")).foregroundStyle(SettingsInk.secondary)
                }
            }
            if holidays {
                SettingsRule()
                Text(strings.text("holidays.help"))
                    .font(.system(size: 12)).foregroundStyle(SettingsInk.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 20).padding(.vertical, 12)
            }
        }
        .onExitCommand(perform: close)
        .onAppear {
            searching = true
            let locale = strings.locale
            let codes = holidays ? Array(PublicHolidays.catalog.keys) : CalendarConfiguration.regionCodes
            let pinned = model.display.holidayRegions
            regions = codes.map { code in
                (code: code, name: locale.localizedString(forRegionCode: code) ?? code)
            }.sorted {
                if holidays && pinned.contains($0.code) != pinned.contains($1.code) {
                    return pinned.contains($0.code)
                }
                return $0.name.compare($1.name, locale: locale) == .orderedAscending
            }
        }
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(SettingsInk.secondary)
            TextField(strings.text("region.search"), text: $search)
                .textFieldStyle(.plain).focused($searching)
        }
        .padding(.horizontal, 10)
        .frame(height: 33)
        .background(.white.opacity(0.6), in: RoundedRectangle(cornerRadius: 8))
        .overlay {
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(searching ? SettingsInk.bronze : SettingsInk.rule, lineWidth: 1)
                .allowsHitTesting(false)
        }
        .padding(.horizontal, 16).padding(.top, 12).padding(.bottom, 8)
    }

    private func matches(_ item: (code: String, name: String)) -> Bool {
        let term = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return term.isEmpty || item.code.caseInsensitiveCompare(term) == .orderedSame ||
            item.name.range(of: term, options: [.caseInsensitive, .diacriticInsensitive], locale: strings.locale) != nil
    }

    private func choice(_ code: String?, name: String) -> some View {
        let selected = holidays ? model.display.holidayRegions.contains(code ?? "") : model.display.region == code
        return Button {
            if holidays, let code {
                if selected { model.display.holidayRegions.remove(code) }
                else { model.display.holidayRegions.insert(code) }
            } else {
                model.display.region = code
                close()
            }
        } label: {
            HStack {
                if holidays {
                    Image(systemName: selected ? "checkmark.square.fill" : "square")
                        .foregroundStyle(selected ? Color.cinnabar : Color.ink.opacity(0.48))
                }
                Text(name).multilineTextAlignment(.leading)
                Spacer()
                if !holidays && selected { Image(systemName: "checkmark").foregroundStyle(Color.cinnabar) }
                if let code {
                    Text(code).font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(SettingsInk.secondary)
                }
            }
        }
        .buttonStyle(SettingsRowStyle(selected: selected))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
