import SwiftUI
import EventKit
import Combine

struct CalendarView: View {
    @ObservedObject var model: CalendarModel
    let menuBar: CalendarMenuBar
    @Environment(\.openWindow) private var openWindow
    @State private var today = Date()
    @State private var settingsHovered = false
    @State private var fullScreen = false
    private var calendar: Calendar { model.configuration.calendar }

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let scale = min(1.08, max(0.58, min(width / 1456, proxy.size.height / 927)))
            ZStack {
                Walnut()
                VStack(spacing: 0) {
                    header(scale)
                    HStack(spacing: 0) {
                        TurningMonth(model: model, scale: scale, today: today)
                            .padding(.leading, 20 * scale)
                            .padding(.trailing, model.display.sidebar ? 0 : 20 * scale)
                        if model.display.sidebar {
                            AgendaView(model: model, scale: scale)
                                .frame(width: max(254, width * 0.305))
                        }
                    }
                    .padding(.top, 20 * scale)
                    .padding(.bottom, 36 * scale)
                }
                WalnutEdge(headerHeight: headerHeight(scale))
            }
        }
        .ignoresSafeArea()
        .frame(minWidth: 820, minHeight: 545)
        .onAppear {
            menuBar.connect(model: model, openWindow: openWindow)
            fullScreen = menuBar.window?.styleMask.contains(.fullScreen) == true
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didEnterFullScreenNotification)
            .merge(with: NotificationCenter.default.publisher(for: NSWindow.didExitFullScreenNotification))) { note in
                if note.object as? NSWindow === menuBar.window {
                    fullScreen = note.name == NSWindow.didEnterFullScreenNotification
                }
            }
        .onChange(of: model.display) { menuBar.refresh() }
        .sheet(item: $model.editing) { appointment in
            Editor(model: model, draft: appointment)
        }
        .sheet(isPresented: $model.search) { SearchView(model: model) }
        .sheet(isPresented: $model.showSources) { CalendarSourcesView(model: model) }
        .task(id: model.page.interval) { await model.reload(force: false) }
        .onReceive(NotificationCenter.default.publisher(for: .EKEventStoreChanged)
            .merge(with: NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification))
            .debounce(for: .milliseconds(350), scheduler: RunLoop.main)) { _ in
                Task { await model.reload() }
            }
        .alert(model.strings.text("error.storage"), isPresented: Binding(get: { model.error != nil }, set: { if !$0 { model.error = nil } })) {
            Button(model.strings.text("ok")) { model.error = nil }
        } message: { Text(model.error ?? "") }
        .onReceive(NotificationCenter.default.publisher(for: NSLocale.currentLocaleDidChangeNotification)
            .merge(with: NotificationCenter.default.publisher(for: .NSSystemTimeZoneDidChange))) { _ in
            let now = Date()
            let changedZone = calendar.timeZone != .current
            let oldInterval = model.page.interval
            model.refreshConfiguration(previousToday: today, now: now)
            if changedZone {
                today = now
                if oldInterval == model.page.interval { Task { await model.reload() } }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in
            let now = Date()
            if let selected = model.page.selected, calendar.isDate(selected, inSameDayAs: today) {
                model.select(now)
            } else if model.page.selected == nil {
                model.show(CalendarPage(browsing: model.page.month, today: now, calendar: calendar))
            }
            today = now
        }
    }

    private func headerHeight(_ scale: CGFloat) -> CGFloat { max(62, 71 * scale) }

    private func header(_ scale: CGFloat) -> some View {
        let size = max(17, 26 * scale)
        return ZStack {
            WindowDragArea(menuBar: menuBar)
            HStack(spacing: 20 * scale) {
                Button { model.moveMonth(-1) } label: { Image(systemName: "chevron.left") }.help(model.strings.text("calendar.previous"))
                Button { model.jump.toggle() } label: {
                    let year = model.configuration.alternateYear(on: model.page.selected ?? model.page.month)
                    VStack(spacing: 0) {
                        Text(model.strings.monthTitle(model.page.selected ?? model.page.month, calendar: calendar))
                            .font(.song((year == nil ? 42 : 32) * scale))
                        if let year {
                            Text(year).font(.song(max(12, 19 * scale))).foregroundStyle(Color.gold)
                        }
                    }
                    .lineLimit(1).minimumScaleFactor(0.65)
                    .frame(width: (model.strings.isChinese && calendar.identifier == .gregorian ? 216 : 330) * scale)
                }
                .help(model.strings.text("calendar.jump"))
                .popover(isPresented: $model.jump) { DateJump(model: model) }
                Button { model.moveMonth(1) } label: { Image(systemName: "chevron.right") }.help(model.strings.text("calendar.next"))
            }
            HStack(spacing: 20 * scale) {
                HStack(spacing: 1) {
                    BrassButton(symbol: "xmark", tint: .cinnabar, title: model.strings.text("window.close"),
                                shortcut: "⌘W") { menuBar.window?.performClose(nil) }
                    BrassButton(symbol: "minus", tint: Color(rgb: 0xb47121), title: model.strings.text("window.minimize"),
                                shortcut: "⌘M") { menuBar.window?.miniaturize(nil) }
                        .disabled(fullScreen)
                    LinearGradient(colors: [.clear, .gold.opacity(0.62), .clear], startPoint: .top, endPoint: .bottom)
                        .frame(width: 1, height: 34)
                        .shadow(color: .black, radius: 0.5, x: 1)
                        .padding(.leading, 9)
                        .accessibilityHidden(true)
                }
                Button { model.showDisplaySettings.toggle() } label: {
                    let active = model.showDisplaySettings || settingsHovered
                    Image(systemName: "slider.horizontal.3")
                        .foregroundStyle(model.syncError == nil && !active ? Color.cream : .gold)
                        .frame(width: max(26, size + 6), height: max(26, size + 6))
                        .background {
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .fill(.black.opacity(0.22))
                                .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Color.gold.opacity(0.48), lineWidth: 0.8))
                                .padding(-5)
                                .opacity(active ? 1 : 0)
                        }
                        .animation(.easeOut(duration: 0.14), value: active)
                }
                .onHover { settingsHovered = $0 }
                .accessibilityLabel(model.strings.text("calendar.settings"))
                .help(model.syncError ?? model.strings.text("help.settings"))
                .popover(isPresented: $model.showDisplaySettings, arrowEdge: .bottom) {
                    DisplaySettingsView(model: model)
                        .presentationBackground(Color(rgb: 0xfff9ef))
                }
                Spacer()
                Button { model.select(Date()) } label: {
                    Text(model.strings.text("calendar.today")).font(.song(size)).padding(.horizontal, 13 * scale).padding(.vertical, 3)
                        .background(.black.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(.black.opacity(0.55), lineWidth: 1))
                }
                .help(model.strings.text("help.today"))
                Button { model.search = true } label: { Image(systemName: "magnifyingglass") }.help(model.strings.text("help.search"))
                Button { model.add() } label: { Image(systemName: "plus") }.help(model.strings.text("help.new"))
            }
            .padding(.leading, max(12, 21 * scale))
            .padding(.trailing, 26 * scale)
        }
        .font(.system(size: size, weight: .medium))
        .foregroundStyle(Color.cream)
        .buttonStyle(WoodButton())
        .frame(height: headerHeight(scale))
        .background(WalnutHeader())
        .overlay(alignment: .bottom) {
            VStack(spacing: 0) {
                Color.black.opacity(0.48).frame(height: 1)
                Color.gold.opacity(0.23).frame(height: 0.5)
            }
            .padding(.horizontal, 5)
            .allowsHitTesting(false)
        }
    }


}

struct WoodButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.padding(5).contentShape(Rectangle())
            .shadow(color: .black.opacity(0.76), radius: 0.8, y: 1)
            .opacity(configuration.isPressed ? 0.64 : 1)
            .offset(y: configuration.isPressed ? 1 : 0)
    }
}

private struct BrassButton: View {
    let symbol: String
    let tint: Color
    let title: String
    let shortcut: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 12, weight: .bold))
        }
        .buttonStyle(BrassStyle(highlight: hovering ? tint : Color(rgb: 0x4b2a17)))
        .onHover { hovering = $0 }
        .accessibilityLabel(title)
        .help("\(title)  \(shortcut)")
    }

    private struct BrassStyle: ButtonStyle {
        let highlight: Color
        @Environment(\.isEnabled) private var enabled
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        func makeBody(configuration: Configuration) -> some View {
            let pressed = configuration.isPressed
            ZStack {
                Circle().fill(.black.opacity(0.68))
                    .shadow(color: .gold.opacity(0.45), radius: 0.45, y: 0.7)
                Circle().fill(highlight)
                    .overlay(Circle().fill(LinearGradient(colors: [.black.opacity(0.42), .clear, .gold.opacity(0.13)],
                                                           startPoint: .top, endPoint: .bottom)))
                    .overlay(Circle().strokeBorder(LinearGradient(
                        colors: [Color(rgb: 0xf0cd8b), Color(rgb: 0xa46a32), Color(rgb: 0x785025), .gold],
                        startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1.5))
                    .padding(1)
                configuration.label.foregroundStyle(Color.cream)
                    .shadow(color: .black.opacity(0.8), radius: 0.4, y: 0.6)
            }
            .frame(width: 26, height: 26)
            .offset(y: pressed && !reduceMotion ? 1 : 0)
            .opacity(enabled ? (pressed ? 0.76 : 1) : 0.45)
            .frame(width: 36, height: 38)
            .contentShape(Rectangle())
            .animation(.easeOut(duration: 0.13), value: highlight)
        }
    }
}

private struct WindowDragArea: NSViewRepresentable {
    let menuBar: CalendarMenuBar
    class Handle: NSView {
        weak var menuBar: CalendarMenuBar?
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            NotificationCenter.default.removeObserver(self)
            guard let window else { return }
            menuBar?.window = window
            hideControls(nil)
            for name in [NSWindow.didBecomeKeyNotification, NSWindow.didExitFullScreenNotification] {
                NotificationCenter.default.addObserver(self, selector: #selector(hideControls(_:)),
                                                       name: name, object: window)
            }
        }

        @objc private func hideControls(_ notification: Notification?) {
            for button in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
                window?.standardWindowButton(button)?.isHidden = true
            }
        }

        override func mouseDown(with event: NSEvent) {
            if event.clickCount == 2 { window?.toggleFullScreen(nil) }
            else { window?.performDrag(with: event) }
        }
    }
    func makeNSView(context: Context) -> Handle {
        let handle = Handle()
        handle.menuBar = menuBar
        return handle
    }
    func updateNSView(_ view: Handle, context: Context) {}
}
