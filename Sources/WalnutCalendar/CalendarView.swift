import SwiftUI
import EventKit
import Combine

struct CalendarView: View {
    @ObservedObject var model: CalendarModel
    @State private var today = Date()
    private let calendar = Calendar.gregorian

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
        .sheet(item: $model.editing) { appointment in
            Editor(model: model, draft: appointment)
        }
        .sheet(isPresented: $model.search) { SearchView(model: model) }
        .sheet(isPresented: $model.showSources) { CalendarSourcesView(model: model) }
        .task(id: model.page.month) { await model.reload(force: false) }
        .onReceive(NotificationCenter.default.publisher(for: .EKEventStoreChanged)
            .merge(with: NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification))
            .debounce(for: .milliseconds(350), scheduler: RunLoop.main)) { _ in
                Task { await model.reload() }
            }
        .alert("日程存储异常", isPresented: Binding(get: { model.error != nil }, set: { if !$0 { model.error = nil } })) {
            Button("好") { model.error = nil }
        } message: { Text(model.error ?? "") }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in
            let now = Date()
            if let selected = model.page.selected, calendar.isDate(selected, inSameDayAs: today) {
                model.select(now)
            } else if model.page.selected == nil {
                model.show(CalendarPage(browsing: model.page.month, today: now))
            }
            today = now
        }
    }

    private func headerHeight(_ scale: CGFloat) -> CGFloat { max(62, 71 * scale) }

    private func header(_ scale: CGFloat) -> some View {
        let size = max(17, 26 * scale)
        let year = calendar.component(.year, from: model.page.month)
        let month = calendar.component(.month, from: model.page.month)
        return ZStack {
            WindowDragArea()
            HStack(spacing: 20 * scale) {
                Button { model.moveMonth(-1) } label: { Image(systemName: "chevron.left") }.help("上个月")
                Button { model.jump.toggle() } label: {
                    Text(verbatim: "\(year)年\(month)月").font(.song(42 * scale))
                        .frame(width: 216 * scale)
                }
                .help("跳转到日期")
                .popover(isPresented: $model.jump) { DateJump(model: model) }
                Button { model.moveMonth(1) } label: { Image(systemName: "chevron.right") }.help("下个月")
            }
            HStack(spacing: 20 * scale) {
                Button { model.showDisplaySettings.toggle() } label: {
                    Image(systemName: "slider.horizontal.3")
                        .foregroundStyle(model.syncError == nil ? Color.cream : .gold)
                        .frame(width: max(26, size + 6), height: max(26, size + 6))
                }
                .accessibilityLabel("日历设置")
                .help(model.syncError ?? "显示设置与日历同步 ⇧⌘D")
                .popover(isPresented: $model.showDisplaySettings, arrowEdge: .bottom) {
                    DisplaySettingsView(model: model)
                        .presentationBackground(Color(rgb: 0xfff9ef))
                }
                Spacer()
                Button { model.select(Date()) } label: {
                    Text("今天").font(.song(size)).padding(.horizontal, 13 * scale).padding(.vertical, 3)
                        .background(.black.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(.black.opacity(0.55), lineWidth: 1))
                }
                .help("回到今天 ⌘T")
                Button { model.search = true } label: { Image(systemName: "magnifyingglass") }.help("搜索日程 ⌘F")
                Button { model.add() } label: { Image(systemName: "plus") }.help("新建日程 ⌘N")
            }
            .padding(.horizontal, 26 * scale)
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

private struct WindowDragArea: NSViewRepresentable {
    class Handle: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            NotificationCenter.default.removeObserver(self)
            guard let window else { return }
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
            if event.clickCount == 2 { window?.performZoom(nil) }
            else { window?.performDrag(with: event) }
        }
    }
    func makeNSView(context: Context) -> Handle { Handle() }
    func updateNSView(_ view: Handle, context: Context) {}
}
