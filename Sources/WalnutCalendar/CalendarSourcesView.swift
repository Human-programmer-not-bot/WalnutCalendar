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
        VStack(spacing: 0) {
            HStack {
                Label("日历来源与同步", systemImage: "calendar.badge.clock")
                    .font(.title2.weight(.semibold))
                Spacer()
                if model.refreshing { ProgressView().controlSize(.small) }
                if model.preferences.connected {
                    Button("刷新") { Task { await model.reload() } }.disabled(model.refreshing)
                }
            }.padding(20)
            Divider()
            Form {
                Section("系统日历") {
                    if let error = model.syncError {
                        Text(error).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
                        if model.needsCalendarConsent {
                            Button("确认日历访问权限") {
                                Task { await model.connect() }
                            }.disabled(model.refreshing).buttonStyle(.borderedProminent)
                        } else {
                            Button("打开日历权限设置") {
                                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars")!)
                            }
                        }
                    }
                    if !model.preferences.connected {
                        Text("连接后可选择 Mac 上的 iCloud 日历和节假日订阅。读取日程需要系统的完全访问权限。已有本地日程不会自动上传。")
                            .fixedSize(horizontal: false, vertical: true)
                        Button("连接系统日历") {
                            Task {
                                await model.connect()
                                options = model.preferences
                            }
                        }.disabled(model.refreshing).buttonStyle(.borderedProminent)
                    } else {
                        Text("勾选要显示的日历。若要与 iPhone 同步，请在两台设备上开启同一 Apple 账户的 iCloud 日历。")
                            .fixedSize(horizontal: false, vertical: true)
                        if model.system.sources.isEmpty && !model.refreshing && model.syncError == nil {
                            Text("没有可用日历，请先在 Mac 的「日历」中添加账户。").foregroundStyle(.secondary)
                        }
                        ForEach(model.system.sources) { source in
                            Toggle(isOn: Binding(get: { options.visible.contains(source.id) },
                                                 set: { options.setVisible(source.id, $0) })) {
                                HStack {
                                    Text(source.name)
                                    Spacer()
                                    if options.holidays == source.id { Text("用于节假日") }
                                    else if source.subscribed { Text("订阅 · 只读") }
                                    else if !source.writable { Text("只读") }
                                }
                            }.disabled(options.holidays == source.id)
                        }
                        Picker("新日程默认保存到", selection: $options.destination) {
                            Text("仅此 Mac").tag("")
                            ForEach(choices) { Text($0.name).tag($0.id) }
                            if !options.destination.isEmpty && !choices.contains(where: { $0.id == options.destination }) {
                                Text("来源不可用，请重新选择").tag(options.destination)
                            }
                        }
                        Text("选中可写的 iCloud 日历后，在这里将它设为默认保存位置。").font(.callout).foregroundStyle(.secondary)
                    }
                }
                Section("节假日订阅") {
                    if model.preferences.connected {
                        Picker("日期下方的节假日", selection: Binding(get: { options.holidays },
                                                                    set: { options.setHolidays($0) })) {
                            Text("仅内置节日").tag("")
                            ForEach(model.system.sources) { Text($0.name).tag($0.id) }
                            if !options.holidays.isEmpty && !model.system.sources.contains(where: { $0.id == options.holidays }) {
                                Text("订阅不可用，使用内置节日").tag(options.holidays)
                            }
                        }
                        Text("请选择专门的节假日日历。它的标题会显示在日期下方，和内置节名合并，不再重复列为日程。")
                            .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    Text("在系统「日历」中选「文件 → 新建日历订阅」，或在下方输入可信的 webcal 链接。位置选 iCloud，确认订阅后回到这里刷新。")
                        .fixedSize(horizontal: false, vertical: true)
                    HStack {
                        TextField("webcal://…", text: $subscriptionURL)
                            .textFieldStyle(.roundedBorder)
                        Button(subscriptionURL.isEmpty ? "打开系统日历" : "前往订阅") { openCalendar() }
                            .disabled(!subscriptionURL.isEmpty && link == nil)
                    }
                    if failed { Text("无法打开系统日历，请在「日历」中手动订阅。").foregroundStyle(.red) }
                }
                if model.preferences.connected {
                    Section {
                        Button("断开连接", role: .destructive) {
                            model.configure(CalendarPreferences())
                            options = model.preferences
                        }
                        Text("断开只清除本应用的来源选择和内存数据。系统订阅、权限和日程保持原样。")
                            .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }.formStyle(.grouped)
            Divider()
            HStack {
                if model.preferences.connected {
                    Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                }
                Spacer()
                Button("完成") {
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
