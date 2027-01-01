import SwiftUI

struct CalendarSourcesView: View {
    @ObservedObject var model: CalendarModel
    @State private var options = CalendarPreferences()
    @State private var subscriptionURL = ""
    @State private var failed = false
    @Environment(\.dismiss) private var dismiss

    private var choices: [CalendarSource] {
        model.system.sources.filter { options.visible.contains($0.id) && $0.writable }
    }

    var body: some View {
        let strings = model.strings
        VStack(spacing: 0) {
            HStack {
                Label(strings.text("sources.title"), systemImage: "calendar.badge.clock")
                    .font(.title2.weight(.semibold))
                Spacer()
                if model.refreshing { ProgressView().controlSize(.small) }
                if model.preferences.connected {
                    Button(strings.text("sources.refresh")) { Task { await model.reload() } }.disabled(model.refreshing)
                }
            }.padding(20)
            Divider()
            Form {
                Section(strings.text("sources.system")) {
                    if let error = model.syncError {
                        Text(error).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
                        if model.needsCalendarConsent {
                            Button(strings.text("sources.confirm")) {
                                Task { await model.connect() }
                            }.disabled(model.refreshing).buttonStyle(.borderedProminent)
                        } else {
                            Button(strings.text("sources.permissions")) {
                                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars")!)
                            }
                        }
                    }
                    if !model.preferences.connected {
                        Text(strings.text("sources.intro"))
                            .fixedSize(horizontal: false, vertical: true)
                        Button(strings.text("sources.connect")) {
                            Task {
                                await model.connect()
                                options = model.preferences
                            }
                        }.disabled(model.refreshing).buttonStyle(.borderedProminent)
                    } else {
                        Text(strings.text("sources.select"))
                            .fixedSize(horizontal: false, vertical: true)
                        if model.system.sources.isEmpty && !model.refreshing && model.syncError == nil {
                            Text(strings.text("sources.empty")).foregroundStyle(.secondary)
                        }
                        ForEach(model.system.sources) { source in
                            Toggle(isOn: Binding(get: { options.visible.contains(source.id) },
                                                 set: { options.setVisible(source.id, $0) })) {
                                HStack {
                                    Text(source.name)
                                    Spacer()
                                    if options.holidays.contains(source.id) { Text(strings.text("sources.holidays")) }
                                    else if source.subscribed { Text(strings.text("sources.subscribed")) }
                                    else if !source.writable { Text(strings.text("event.readOnly")) }
                                }
                            }.disabled(options.holidays.contains(source.id))
                        }
                        Picker(strings.text("sources.default"), selection: $options.destination) {
                            Text(strings.text("calendar.local")).tag("")
                            ForEach(choices) { Text($0.name).tag($0.id) }
                            if !options.destination.isEmpty && !choices.contains(where: { $0.id == options.destination }) {
                                Text(strings.text("sources.unavailable")).tag(options.destination)
                            }
                        }
                        Text(strings.text("sources.defaultHelp")).font(.callout).foregroundStyle(.secondary)
                    }
                }
                Section(strings.text("sources.subscriptions")) {
                    if model.preferences.connected {
                        Text(strings.text("sources.holidayPicker")).fontWeight(.medium)
                        ForEach(model.system.sources) { source in
                            holidayToggle(source.id, name: source.name)
                        }
                        let missing = options.holidays.subtracting(model.system.sources.map(\.id))
                        ForEach(missing.sorted(), id: \.self) { id in
                            holidayToggle(id, name: strings.text("sources.fallback"))
                        }
                        Text(strings.text("sources.holidayHelp"))
                            .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    Text(strings.text("sources.instructions"))
                        .fixedSize(horizontal: false, vertical: true)
                    HStack {
                        TextField("webcal://…", text: $subscriptionURL)
                            .textFieldStyle(.roundedBorder)
                        Button(subscriptionURL.isEmpty ? strings.text("sources.open") : strings.text("sources.subscribe")) { openCalendar() }
                            .disabled(!subscriptionURL.isEmpty && link == nil)
                    }
                    if failed { Text(strings.text("sources.openFailed")).foregroundStyle(.red) }
                }
                if model.preferences.connected {
                    Section {
                        Button(strings.text("sources.disconnect"), role: .destructive) {
                            model.configure(CalendarPreferences())
                            options = model.preferences
                        }
                        Text(strings.text("sources.disconnectHelp"))
                            .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }.formStyle(.grouped)
            Divider()
            HStack {
                if model.preferences.connected {
                    Button(strings.text("cancel")) { dismiss() }.keyboardShortcut(.cancelAction)
                }
                Spacer()
                Button(strings.text("done")) {
                    if model.preferences.connected && options != model.preferences {
                        model.configure(options)
                        Task { await model.reload() }
                    }
                    dismiss()
                }.keyboardShortcut(.defaultAction).disabled(model.refreshing)
            }.padding(16)
        }
        .frame(width: 520, height: 540)
        .onAppear { options = model.preferences }
    }

    private func holidayToggle(_ id: String, name: String) -> some View {
        Toggle(name, isOn: Binding(get: { options.holidays.contains(id) },
                                  set: { options.setHoliday(id, $0) }))
    }

    private var link: URL? {
        guard let url = URL(string: subscriptionURL.trimmingCharacters(in: .whitespacesAndNewlines)),
              url.scheme?.lowercased() == "webcal", let host = url.host, !host.isEmpty,
              url.user == nil, url.password == nil else { return nil }
        return url
    }

    private func openCalendar() {
        failed = false
        let workspace = NSWorkspace.shared
        guard let app = workspace.urlForApplication(withBundleIdentifier: "com.apple.iCal") else { failed = true; return }
        if let link {
            workspace.open([link], withApplicationAt: app, configuration: .init()) { _, error in
                if error != nil { DispatchQueue.main.async { failed = true } }
            }
        } else {
            workspace.openApplication(at: app, configuration: .init()) { _, error in
                if error != nil { DispatchQueue.main.async { failed = true } }
            }
        }
    }
}
