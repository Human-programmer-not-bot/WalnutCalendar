import SwiftUI

struct AgendaView: View {
    @ObservedObject var model: CalendarModel
    private var strings: L10n { model.strings }
    let scale: CGFloat
    private var calendar: Calendar { model.configuration.calendar }

    var body: some View {
        let selected = model.page.selected
        let month = model.page.month
        let range = model.page.interval
        let events = selected.map { model.agenda.events(on: $0, calendar: calendar) }
            ?? model.agenda.events.filter { $0.overlaps(range) }
        VStack(spacing: 0) {
            Group {
                if let selected {
                    Text(String(calendar.component(.day, from: selected)))
                        .font(.custom("Baskerville", size: 176 * scale))
                } else {
                    Text(calendar.identifier == .chinese ? LunarDate(month, calendar: calendar, strings: strings).month :
                            month.formatted(calendar.dateStyle.month(.abbreviated)))
                        .font(.song(108 * scale)).lineLimit(1).minimumScaleFactor(0.65)
                }
            }
                .foregroundStyle(LinearGradient(colors: [.cream, .gold, Color(rgb: 0xe8ac58), .cream],
                                                startPoint: .topLeading, endPoint: .bottomTrailing))
                .shadow(color: .black.opacity(0.8), radius: 1.5, x: 1, y: 2)
                .frame(height: 164 * scale)
            Group {
                if let selected {
                    Text(calendar.weekdayName(selected, locale: strings.locale))
                } else {
                    Text(calendar.identifier == .chinese ? String(LunarDate.year(of: month, calendar: calendar)) :
                            month.formatted(calendar.dateStyle.year()))
                }
            }
            .font(.song(37 * scale))
            if let details = selected.map({ model.dayNotes($0).details }), !details.isEmpty {
                Text(details)
                    .font(.song(22 * scale)).lineLimit(2).minimumScaleFactor(0.75)
                    .multilineTextAlignment(.center).help(details)
                    .foregroundStyle(Color.cream.opacity(0.92))
                    .padding(.top, 6 * scale)
            }
            Rectangle().fill(LinearGradient(colors: [.cream, .gold, Color(rgb: 0x9d5a25)],
                                             startPoint: .top, endPoint: .bottom))
                .frame(height: 2.5).shadow(color: .black, radius: 1, y: 1)
                .padding(.top, (selected == nil ? 35 : 20) * scale).padding(.bottom, 20 * scale)
            Text(selected == nil ? strings.text("agenda.month") : strings.text("agenda.day")).font(.song(32 * scale))
                .frame(maxWidth: .infinity, alignment: .leading).padding(.bottom, 14 * scale)
            if events.isEmpty {
                Button { model.add() } label: {
                    Label(strings.text("agenda.add"), systemImage: "plus")
                        .font(.song(26 * scale)).foregroundStyle(Color.cream.opacity(0.82))
                        .padding(.vertical, 8).frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                }.buttonStyle(.plain)
                Spacer()
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(events) { event in
                            AgendaRow(event: event, strings: strings, date: selected, scale: scale) { model.editing = event }
                        }
                    }
                }.id(model.page)
            }
        }
        .foregroundStyle(Color.cream)
        .shadow(color: .black.opacity(0.55), radius: 0.7, y: 1)
        .padding(.horizontal, 40 * scale)
        .padding(.top, 42 * scale)
    }
}

private struct AgendaRow: View {
    let event: Appointment
    let strings: L10n
    let date: Date?
    let scale: CGFloat
    let edit: () -> Void
    @State private var hover = false

    @ViewBuilder
    private var timeLabel: some View {
        if date == nil {
            let calendar = strings.locale.calendar
            Text(calendar.identifier == .chinese ? LunarDate(event.start, calendar: calendar, strings: strings).short :
                    event.start.formatted(Date.FormatStyle(locale: strings.locale, calendar: calendar).month(.defaultDigits).day()))
                .font(.song(25 * scale)).fixedSize()
        } else if event.origin?.allDay == true {
            Text(strings.text("agenda.allDay")).font(.song(26 * scale))
        } else if let date, event.start < date {
            Text(strings.text("agenda.ongoing")).font(.song(26 * scale))
        } else {
            Text(Calendar.gregorian.clockTime(event.start, locale: strings.locale))
                .font(.numeral(32 * scale)).fixedSize()
        }
    }

    private var helpText: String {
        [event.displayTitle(in: strings), event.displayTime(in: strings), event.origin?.calendarName ?? strings.text("calendar.local")].joined(separator: "\n")
    }

    var body: some View {
        Button(action: edit) {
            HStack(spacing: 16 * scale) {
                Stud(tag: event.tag, size: 15 * scale)
                timeLabel.lineLimit(1)
                Text(event.displayTitle(in: strings)).font(.song(29 * scale)).lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(8 * scale)
            .background(Color.white.opacity(hover ? 0.12 : 0), in: RoundedRectangle(cornerRadius: 6))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).onHover { hover = $0 }
        .help(helpText)
    }
}

private extension Appointment {
    func displayTime(in strings: L10n) -> String {
        guard origin?.allDay == true else {
            return strings.date(start, style: .numeric, time: .shortened) + " – "
                + strings.date(end, style: .numeric, time: .shortened)
        }
        let last = end.addingTimeInterval(-1)
        let firstDay = strings.date(start, style: .abbreviated)
        let range = Calendar.gregorian.isDate(start, inSameDayAs: last)
            ? firstDay : firstDay + " – " + strings.date(last, style: .abbreviated)
        return strings.text("event.allDay", range)
    }

    func searchTime(in strings: L10n) -> String {
        if origin?.allDay == true {
            return strings.text("event.allDay", strings.date(start, style: .numeric))
        }
        return strings.date(start, style: .numeric, time: .shortened)
    }
}

struct Editor: View {
    @ObservedObject var model: CalendarModel
    private var strings: L10n { model.strings }
    @State var draft: Appointment
    @State private var deleting = false
    @State private var saving = false
    @State private var destination = ""
    @State private var failure: String?
    @FocusState private var typing: Bool
    private var existing: Bool { draft.origin != nil || model.agenda.events.contains { $0.id == draft.id } }
    private var unavailable: Bool {
        !destination.isEmpty && !model.destinations.contains { $0.id == destination }
    }

    var body: some View {
        if let source = draft.origin, !source.editable {
            VStack(alignment: .leading, spacing: 14) {
                Label(strings.text("event.source", source.calendarName), systemImage: "lock").foregroundStyle(.secondary)
                Text(draft.displayTitle(in: strings)).font(.title2.weight(.semibold)).lineLimit(4)
                Text(draft.displayTime(in: strings))
                AlternateDateLabel(model: model, date: draft.start)
                if !draft.notes.isEmpty {
                    ScrollView { Text(draft.notes).frame(maxWidth: .infinity, alignment: .leading) }
                        .frame(maxHeight: 180)
                }
                Button(strings.text("done")) { model.editing = nil }.keyboardShortcut(.defaultAction)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }.textSelection(.enabled).padding(24).frame(width: 425)
        } else {
            editForm
        }
    }

    private var editForm: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(existing ? strings.text("event.edit") : strings.text("event.new")).font(.title2.weight(.semibold))
            TextField(strings.text("event.title"), text: $draft.title).font(.title3).focused($typing)
            Form {
                if let source = draft.origin {
                    LabeledContent(strings.text("calendar"), value: source.calendarName)
                } else if existing {
                    LabeledContent(strings.text("calendar"), value: strings.text("calendar.local"))
                } else if model.preferences.connected {
                    Picker(strings.text("event.saveTo"), selection: $destination) {
                        Text(strings.text("calendar.local")).tag("")
                        ForEach(model.destinations) { Text($0.name).tag($0.id) }
                        if unavailable { Text(strings.text("event.unavailable")).tag(destination) }
                    }
                }
                CalendarDateInput(model: model, date: draft.start, end: draft.end) {
                    CalendarField(title: strings.text("event.start"), strings: strings, selection: Binding(get: { draft.start }, set: { date in
                        let duration = max(60, draft.end.timeIntervalSince(draft.start))
                        draft.start = date
                        draft.end = date.addingTimeInterval(duration)
                    }), time: true)
                    CalendarField(title: strings.text("event.end"), strings: strings, selection: $draft.end, time: true)
                }
                if draft.end <= draft.start {
                    Text(strings.text("event.invalidEnd")).foregroundStyle(.red)
                }
                if destination.isEmpty { tagPicker }
            }
            TextField(strings.text("event.notes"), text: $draft.notes, axis: .vertical).lineLimit(3...6)
            if unavailable { Text(strings.text("event.checkSources")).foregroundStyle(.red) }
            if let failure { Text(failure).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true) }
            HStack {
                if existing {
                    Button(strings.text("event.delete"), role: .destructive) { deleting = true }
                        .disabled(unavailable)
                        .confirmationDialog(draft.origin == nil ? strings.text("event.confirmLocal") : strings.text("event.confirmRemote"),
                                            isPresented: $deleting, titleVisibility: .visible) {
                            Button(strings.text("delete"), role: .destructive) { commit { try await model.remove(draft) } }
                            Button(strings.text("cancel"), role: .cancel) {}
                        }
                }
                Spacer()
                if saving { ProgressView().controlSize(.small) }
                Button(strings.text("cancel")) { model.editing = nil }.keyboardShortcut(.cancelAction)
                Button(strings.text("save")) {
                    draft.title = draft.title.trimmingCharacters(in: .whitespacesAndNewlines)
                    commit { try await model.commit(draft, destination: destination) }
                }.keyboardShortcut(.defaultAction).disabled(!draft.valid || unavailable)
            }
        }
        .padding(24).frame(width: 510)
        .disabled(saving).interactiveDismissDisabled(saving)
        .onAppear {
            destination = draft.origin?.calendarID ?? (existing ? "" : model.preferences.destination)
            typing = true
        }
    }

    private var tagPicker: some View {
        LabeledContent(strings.text("event.tag")) {
            HStack(spacing: 10) {
                ForEach(Tag.allCases, id: \.self) { tag in
                    Button { draft.tag = tag } label: {
                        Circle().fill(tag.tint).frame(width: 21, height: 21)
                            .overlay { if tag == draft.tag { Image(systemName: "checkmark").foregroundStyle(.white) } }
                    }
                    .buttonStyle(.plain).help(strings.text(tag.rawValue)).accessibilityLabel(strings.text(tag.rawValue))
                }
            }.padding(.vertical, 5)
        }
    }

    private func commit(_ action: @escaping @MainActor () async throws -> Void) {
        guard !saving else { return }
        saving = true
        Task {
            defer { saving = false }
            do {
                try await action()
                model.editing = nil
            } catch {
                failure = strings.text("error.write", strings.message(for: error))
            }
        }
    }
}

struct SearchView: View {
    @ObservedObject var model: CalendarModel
    private var strings: L10n { model.strings }
    @State private var query = ""
    @FocusState private var typing: Bool

    var body: some View {
        let matches = model.agenda.matching(query, strings: strings)
        VStack(spacing: 14) {
            HStack {
                TextField(strings.text("search.prompt"), text: $query).focused($typing).controlSize(.large)
                Button(strings.text("cancel")) { model.search = false }.keyboardShortcut(.cancelAction)
            }
            if model.preferences.connected {
                Text(strings.text("search.range")).font(.caption).foregroundStyle(.secondary)
            }
            if matches.isEmpty && model.refreshing {
                ProgressView(strings.text("search.loading")).frame(maxHeight: .infinity)
            } else if matches.isEmpty {
                ContentUnavailableView(strings.text("search.empty"), systemImage: "calendar")
            } else {
                List(matches) { event in
                    Button {
                        model.select(event.start)
                        model.search = false
                    } label: {
                        HStack {
                            Stud(tag: event.tag)
                            Text(event.displayTitle(in: strings)).lineLimit(1)
                            Spacer()
                            Text(event.searchTime(in: strings))
                                .foregroundStyle(.secondary)
                        }.padding(.vertical, 6).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
            }
        }.padding(20).frame(width: 475, height: 360)
            .onAppear { typing = true }
            .task(id: model.page.month) { await model.reload(force: false) }
    }
}

/// Changing the field calendar only reformats the existing Date bindings.
private struct CalendarDateInput<Fields: View>: View {
    @ObservedObject var model: CalendarModel
    let date: Date
    var end: Date? = nil
    @ViewBuilder let fields: () -> Fields
    @State private var selection: CalendarSystem?

    private var options: [CalendarSystem] {
        var result = [model.configuration.primary]
        if let alternate = model.configuration.annotations.alternate {
            result.append(.matching(alternate.identifier))
        }
        if !result.contains(.gregorian) { result.append(.gregorian) }
        return result
    }

    var body: some View {
        let systems = options
        let system = selection.flatMap { systems.contains($0) ? $0 : nil } ?? model.configuration.primary
        let calendar = system == model.configuration.primary ? model.configuration.calendar :
            system.calendar(in: model.strings.locale)
        if systems.count > 1 {
            Picker(model.strings.text("calendar.input"), selection: Binding(get: { system }, set: { selection = $0 })) {
                ForEach(systems, id: \.self) { option in
                    Text(option.name(in: model.strings)).tag(option)
                }
            }.pickerStyle(.menu)
        }
        fields()
            .environment(\.calendar, calendar)
            .environment(\.locale, calendar.locale ?? model.strings.locale)
            .id(system)
        let comparison = system == model.configuration.primary ? model.configuration.annotations.alternate :
            model.configuration.calendar
        if let other = comparison {
            let last = end.flatMap { other.isDate($0, inSameDayAs: date) ? nil : $0 }
            let range = model.strings.fullDate(date, calendar: other)
                + (last.map { " – " + model.strings.fullDate($0, calendar: other) } ?? "")
            Text(range).font(.callout).foregroundStyle(.secondary)
        }
    }
}

private struct AlternateDateLabel: View {
    let model: CalendarModel
    let date: Date

    var body: some View {
        if let other = model.configuration.annotations.alternate {
            Text(model.strings.fullDate(date, calendar: other))
                .font(.callout).foregroundStyle(.secondary)
        }
    }
}

struct DateJump: View {
    @ObservedObject var model: CalendarModel
    private var strings: L10n { model.strings }
    @State private var date = Date()
    var body: some View {
        VStack(spacing: 14) {
            CalendarDateInput(model: model, date: date) {
                CalendarField(title: strings.text("calendar.jumpTo"), strings: strings, selection: $date, time: false)
            }
            Button(strings.text("calendar.go")) { model.select(date); model.jump = false }
                .keyboardShortcut(.defaultAction)
        }.padding(18).onAppear { date = model.page.selected ?? model.page.month }
    }
}
