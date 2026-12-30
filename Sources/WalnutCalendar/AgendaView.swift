import SwiftUI

struct AgendaView: View {
    @ObservedObject var model: CalendarModel
    let scale: CGFloat
    private let calendar = Calendar.gregorian

    var body: some View {
        let selected = model.page.selected
        let month = model.page.month
        let range = calendar.dateInterval(of: .month, for: month)!
        let events = selected.map { model.agenda.events(on: $0) }
            ?? model.agenda.events.filter { $0.overlaps(range) }
        VStack(spacing: 0) {
            Group {
                if let selected {
                    Text(String(calendar.component(.day, from: selected)))
                        .font(.custom("Baskerville", size: 176 * scale))
                } else {
                    Text("\(calendar.component(.month, from: month))月")
                        .font(.song(108 * scale))
                }
            }
                .foregroundStyle(LinearGradient(colors: [.cream, .gold, Color(rgb: 0xe8ac58), .cream],
                                                startPoint: .topLeading, endPoint: .bottomTrailing))
                .shadow(color: .black.opacity(0.8), radius: 1.5, x: 1, y: 2)
                .frame(height: 164 * scale)
            Text(selected.map(calendar.weekdayName) ?? "\(calendar.component(.year, from: month))年")
                .font(.song(37 * scale))
            if let details = selected.map({ model.dayNotes($0).details }), !details.isEmpty {
                Text(details)
                    .font(.song(22 * scale)).lineLimit(1).minimumScaleFactor(0.75)
                    .foregroundStyle(Color.cream.opacity(0.92))
                    .padding(.top, 6 * scale)
            }
            Rectangle().fill(LinearGradient(colors: [.cream, .gold, Color(rgb: 0x9d5a25)],
                                             startPoint: .top, endPoint: .bottom))
                .frame(height: 2.5).shadow(color: .black, radius: 1, y: 1)
                .padding(.top, (selected == nil ? 35 : 20) * scale).padding(.bottom, 20 * scale)
            Text(selected == nil ? "全月安排" : "当日安排").font(.song(32 * scale))
                .frame(maxWidth: .infinity, alignment: .leading).padding(.bottom, 14 * scale)
            if events.isEmpty {
                Button { model.add() } label: {
                    Label("添加日程", systemImage: "plus")
                        .font(.song(26 * scale)).foregroundStyle(Color.cream.opacity(0.82))
                        .padding(.vertical, 8).frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                }.buttonStyle(.plain)
                Spacer()
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(events) { event in
                            AgendaRow(event: event, date: selected, scale: scale) { model.editing = event }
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
    let date: Date?
    let scale: CGFloat
    let edit: () -> Void
    @State private var hover = false

    @ViewBuilder
    private var timeLabel: some View {
        if date == nil {
            Text(event.start, format: .dateTime.month(.defaultDigits).day())
                .font(.song(25 * scale)).fixedSize()
        } else if event.origin?.allDay == true {
            Text("全天").font(.song(26 * scale))
        } else if let date, event.start < date {
            Text("跨日").font(.song(26 * scale))
        } else {
            Text(Calendar.gregorian.clockTime(event.start))
                .font(.numeral(32 * scale)).fixedSize()
        }
    }

    private var helpText: String {
        [event.title, event.displayTime, event.origin?.calendarName ?? "仅此 Mac"].joined(separator: "\n")
    }

    var body: some View {
        Button(action: edit) {
            HStack(spacing: 16 * scale) {
                Stud(tag: event.tag, size: 15 * scale)
                timeLabel
                Text(event.title).font(.song(29 * scale)).lineLimit(1)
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
    var displayTime: String {
        guard origin?.allDay == true else { return start.formatted() + " – " + end.formatted() }
        let last = end.addingTimeInterval(-1)
        let firstDay = start.formatted(date: .abbreviated, time: .omitted)
        if Calendar.gregorian.isDate(start, inSameDayAs: last) { return firstDay + " 全天" }
        return firstDay + " – " + last.formatted(date: .abbreviated, time: .omitted) + " 全天"
    }
}

struct Editor: View {
    @ObservedObject var model: CalendarModel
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
                Label("只读 · " + source.calendarName, systemImage: "lock").foregroundStyle(.secondary)
                Text(draft.title).font(.title2.weight(.semibold)).lineLimit(4)
                Text(draft.displayTime)
                if !draft.notes.isEmpty {
                    ScrollView { Text(draft.notes).frame(maxWidth: .infinity, alignment: .leading) }
                        .frame(maxHeight: 180)
                }
                Button("完成") { model.editing = nil }.keyboardShortcut(.defaultAction)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }.textSelection(.enabled).padding(24).frame(width: 425)
        } else {
            editForm
        }
    }

    private var editForm: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(existing ? "编辑日程" : "新建日程").font(.title2.weight(.semibold))
            TextField("日程标题", text: $draft.title).font(.title3).focused($typing)
            Form {
                if let source = draft.origin {
                    LabeledContent("日历", value: source.calendarName)
                } else if existing {
                    LabeledContent("日历", value: "仅此 Mac")
                } else if model.preferences.connected {
                    Picker("保存到", selection: $destination) {
                        Text("仅此 Mac").tag("")
                        ForEach(model.destinations) { Text($0.name).tag($0.id) }
                        if unavailable { Text("日历不可用，请重新选择").tag(destination) }
                    }
                }
                DatePicker("开始", selection: Binding(get: { draft.start }, set: { date in
                    let duration = max(60, draft.end.timeIntervalSince(draft.start))
                    draft.start = date
                    draft.end = date.addingTimeInterval(duration)
                }), displayedComponents: [.date, .hourAndMinute])
                DatePicker("结束", selection: $draft.end, displayedComponents: [.date, .hourAndMinute])
                if draft.end <= draft.start {
                    Text("结束时间须晚于开始时间").foregroundStyle(.red)
                }
                if destination.isEmpty { tagPicker }
            }
            TextField("备注", text: $draft.notes, axis: .vertical).lineLimit(3...6)
            if unavailable { Text("日历暂不可用，请检查日历来源。").foregroundStyle(.red) }
            if let failure { Text(failure).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true) }
            HStack {
                if existing {
                    Button("删除日程", role: .destructive) { deleting = true }
                        .disabled(unavailable)
                        .confirmationDialog(draft.origin == nil ? "确定删除这项日程？" : "从系统日历删除这项日程？删除操作会同步到其他关联设备。",
                                            isPresented: $deleting, titleVisibility: .visible) {
                            Button("删除", role: .destructive) { commit { try await model.remove(draft) } }
                            Button("取消", role: .cancel) {}
                        }
                }
                Spacer()
                if saving { ProgressView().controlSize(.small) }
                Button("取消") { model.editing = nil }.keyboardShortcut(.cancelAction)
                Button("保存") {
                    draft.title = draft.title.trimmingCharacters(in: .whitespacesAndNewlines)
                    commit { try await model.commit(draft, destination: destination) }
                }.keyboardShortcut(.defaultAction).disabled(!draft.valid || unavailable)
            }
        }
        .padding(24).frame(width: 425)
        .disabled(saving).interactiveDismissDisabled(saving)
        .onAppear {
            destination = draft.origin?.calendarID ?? (existing ? "" : model.preferences.destination)
            typing = true
        }
    }

    private var tagPicker: some View {
        LabeledContent("标记") {
            HStack(spacing: 10) {
                ForEach(Tag.allCases, id: \.self) { tag in
                    Button { draft.tag = tag } label: {
                        Circle().fill(tag.tint).frame(width: 21, height: 21)
                            .overlay { if tag == draft.tag { Image(systemName: "checkmark").foregroundStyle(.white) } }
                    }
                    .buttonStyle(.plain).help(tag.rawValue).accessibilityLabel(tag.rawValue)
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
                failure = "无法写入日程。\(error.localizedDescription)"
            }
        }
    }
}

struct SearchView: View {
    @ObservedObject var model: CalendarModel
    @State private var query = ""
    @FocusState private var typing: Bool

    var body: some View {
        let matches = model.agenda.matching(query)
        VStack(spacing: 14) {
            HStack {
                TextField("搜索标题或备注", text: $query).focused($typing).controlSize(.large)
                Button("取消") { model.search = false }.keyboardShortcut(.cancelAction)
            }
            if model.preferences.connected {
                Text("系统日历搜索范围为当前浏览月份及前后各 12 个月").font(.caption).foregroundStyle(.secondary)
            }
            if matches.isEmpty && model.refreshing {
                ProgressView("正在加载日程…").frame(maxHeight: .infinity)
            } else if matches.isEmpty {
                ContentUnavailableView("未找到日程", systemImage: "calendar")
            } else {
                List(matches) { event in
                    Button {
                        model.select(event.start)
                        model.search = false
                    } label: {
                        HStack {
                            Stud(tag: event.tag)
                            Text(event.title).lineLimit(1)
                            Spacer()
                            Text(event.start.formatted(date: .numeric, time: event.origin?.allDay == true ? .omitted : .shortened)
                                 + (event.origin?.allDay == true ? " 全天" : ""))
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

struct DateJump: View {
    @ObservedObject var model: CalendarModel
    @State private var date = Date()
    var body: some View {
        VStack(spacing: 14) {
            DatePicker("跳转到", selection: $date, displayedComponents: .date)
            Button("前往") { model.select(date); model.jump = false }
                .keyboardShortcut(.defaultAction)
        }.padding(18).onAppear { date = model.page.selected ?? model.page.month }
    }
}
