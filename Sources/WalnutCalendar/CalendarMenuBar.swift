import SwiftUI
import Combine

/// The status item outlives the calendar window. Rebuild its menu on demand so
/// the date, visibility and available actions reflect the current window.
@MainActor
final class CalendarMenuBar: NSObject, NSMenuDelegate {
    weak var window: NSWindow?
    private var model: CalendarModel?
    private var openWindow: OpenWindowAction?
    private var item: NSStatusItem?
    private var observers = Set<AnyCancellable>()

    func connect(model: CalendarModel, openWindow: OpenWindowAction) {
        self.model = model
        self.openWindow = openWindow
        refresh()
        guard observers.isEmpty else { return }
        let center = NotificationCenter.default
        center.publisher(for: .NSCalendarDayChanged)
            .merge(with: center.publisher(for: .NSSystemTimeZoneDidChange),
                   center.publisher(for: NSLocale.currentLocaleDidChangeNotification),
                   NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification))
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.refresh() }
            .store(in: &observers)
    }

    func refresh() {
        guard let model else { return }
        guard model.display.menuBar else {
            if let item { NSStatusBar.system.removeStatusItem(item) }
            item = nil
            return
        }
        if item == nil {
            let status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
            let menu = NSMenu()
            menu.delegate = self
            menu.autoenablesItems = false
            status.menu = menu
            item = status
        }
        var calendar = model.configuration.calendar
        calendar.timeZone = .current
        let today = Date()
        let day = calendar.component(.day, from: today)
        let label = model.strings.text("app.name") + " · " + model.strings.fullDate(today, calendar: calendar)
        item?.button?.image = Self.icon(day: day)
        item?.button?.toolTip = label
        item?.button?.setAccessibilityLabel(label)
    }

    static func icon(day: Int) -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            NSColor.black.set()
            let outline = NSBezierPath(roundedRect: NSRect(x: 1, y: 1.5, width: 16, height: 14),
                                       xRadius: 2.6, yRadius: 2.6)
            outline.lineWidth = 1.4
            outline.stroke()
            let binding = NSBezierPath()
            binding.lineWidth = 1.5
            binding.lineCapStyle = .round
            binding.move(to: NSPoint(x: 1.5, y: 12.5))
            binding.line(to: NSPoint(x: 16.5, y: 12.5))
            for x in [5.0, 13.0] {
                binding.move(to: NSPoint(x: x, y: 14.5))
                binding.line(to: NSPoint(x: x, y: 17))
            }
            binding.stroke()
            let number = NSAttributedString(string: String(day), attributes: [
                .font: NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .bold),
                .foregroundColor: NSColor.black
            ])
            number.draw(at: NSPoint(x: 9 - number.size().width / 2, y: 7 - number.size().height / 2))
            return true
        }
        image.isTemplate = true
        return image
    }

    private var visible: Bool {
        guard let window else { return false }
        return window.isVisible && !window.isMiniaturized && !NSApp.isHidden
    }

    private var ready: Bool {
        guard let model else { return false }
        return model.editing == nil && !model.search && !model.showSources && model.error == nil
    }

    enum Action { case show, newEvent, search, today, settings, sources }

    func show(_ action: Action = .show) {
        guard let model else { return }
        if NSApp.isHidden { NSApp.unhide(nil) }
        NSApp.activate()
        if let window, window.isVisible || window.isMiniaturized {
            if window.isMiniaturized { window.deminiaturize(nil) }
            window.makeKeyAndOrderFront(nil)
        } else {
            openWindow?(id: "calendar")
        }
        // A menu command must never replace an open editor or its draft.
        guard ready else { return }
        switch action {
        case .show: break
        case .newEvent: model.add()
        case .search: model.search = true
        case .today: model.select(Date())
        case .settings: model.showDisplaySettings = true
        case .sources: model.openSources()
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        guard let model else { return }
        let strings = model.strings
        let calendar = model.configuration.calendar
        let today = Date()
        let date = strings.fullDate(today, calendar: calendar)
        let weekday = today.formatted(calendar.dateStyle.weekday(.wide))
        menu.removeAllItems()
        menu.addItem(withTitle: strings.text("app.name"), action: nil, keyEquivalent: "").isEnabled = false
        menu.addItem(withTitle: "\(date) · \(weekday)", action: nil, keyEquivalent: "").isEnabled = false
        menu.addItem(.separator())

        func add(_ title: String, _ symbol: String, _ selector: Selector, _ key: String = "",
                 enabled: Bool = true) {
            let entry = menu.addItem(withTitle: title, action: selector, keyEquivalent: key)
            entry.target = self
            entry.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
            entry.isEnabled = enabled
            if key == "d" { entry.keyEquivalentModifierMask = [.command, .shift] }
        }
        add(strings.text(visible ? "menu.hide" : "menu.show"), visible ? "eye.slash" : "calendar",
            #selector(toggleWindow))
        add(strings.text("event.new"), "plus", #selector(newEvent), "n", enabled: ready)
        add(strings.text("menu.today"), "arrow.uturn.backward", #selector(todayAction), "t", enabled: ready)
        menu.addItem(.separator())
        add(strings.text("menu.display"), "slider.horizontal.3", #selector(settings), "d", enabled: ready)
        add(strings.text("menu.sources"), "arrow.triangle.2.circlepath", #selector(sources), ",", enabled: ready)
        menu.addItem(.separator())
        add(strings.text("menu.quit", strings.text("app.name")), "power", #selector(quit), "q")
    }

    @objc private func toggleWindow() {
        if visible { NSApp.hide(nil) }
        else { show() }
    }

    @objc private func newEvent() { show(.newEvent) }
    @objc private func todayAction() { show(.today) }
    @objc private func settings() { show(.settings) }
    @objc private func sources() { show(.sources) }
    @objc private func quit() { NSApp.terminate(nil) }
}
