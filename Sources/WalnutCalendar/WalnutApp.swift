import SwiftUI
import Sparkle

@MainActor
private final class AppDelegate: NSObject, NSApplicationDelegate {
    let menuBar = CalendarMenuBar()

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        menuBar.show()
        return false
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Use the signed bundle's artwork even when the Dock has cached an older build.
        guard let url = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
              let icon = NSImage(contentsOf: url), icon.isValid else { return }
        NSApp.applicationIconImage = icon
    }
}

@MainActor
private final class CalendarUpdater: ObservableObject {
    private let controller = SPUStandardUpdaterController(startingUpdater: false, updaterDelegate: nil,
                                                          userDriverDelegate: nil)
    var updater: SPUUpdater { controller.updater }
    @Published private(set) var canCheck = false
    @Published private(set) var checks = false
    @Published private(set) var downloads = false

    init() {
        guard Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") != nil else { return }
        controller.startUpdater()
        updater.publisher(for: \.canCheckForUpdates).assign(to: &$canCheck)
        updater.publisher(for: \.automaticallyChecksForUpdates).assign(to: &$checks)
        updater.publisher(for: \.automaticallyDownloadsUpdates).assign(to: &$downloads)
    }

    func check() { controller.checkForUpdates(nil) }
}

private struct UpdateMenu: View {
    @ObservedObject var updates: CalendarUpdater
    let strings: L10n

    var body: some View {
        Button(strings.text("update.check"), action: updates.check)
            .disabled(!updates.canCheck)
        Toggle(strings.text("update.automatic"), isOn: Binding(
            get: { updates.checks },
            set: { updates.updater.automaticallyChecksForUpdates = $0 }
        ))
        Toggle(strings.text("update.install"), isOn: Binding(
            get: { updates.checks && updates.downloads },
            set: { updates.updater.automaticallyDownloadsUpdates = $0 }
        ))
        .disabled(!updates.checks)
    }
}

@main
struct WalnutApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var model = CalendarModel(defaults: .standard)
    @StateObject private var updates = CalendarUpdater()

    var body: some Scene {
        let strings = model.strings
        let menuBar = appDelegate.menuBar
        Window(strings.text("app.name"), id: "calendar") {
            CalendarView(model: model, menuBar: menuBar)
                .environment(\.locale, strings.locale)
                .environment(\.calendar, model.configuration.calendar)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1040, height: 662)
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(after: .appInfo) {
                if Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") != nil {
                    UpdateMenu(updates: updates, strings: strings)
                }
            }
            CommandGroup(replacing: .newItem) {
                Button(strings.text("event.new")) { menuBar.show(.newEvent) }.keyboardShortcut("n")
                Button(strings.text("calendar.search")) { menuBar.show(.search) }.keyboardShortcut("f")
            }
            CommandMenu(strings.text("calendar")) {
                Button(strings.text("menu.display")) { menuBar.show(.settings) }
                    .keyboardShortcut("d", modifiers: [.command, .shift])
                Button(strings.text("menu.sources")) { menuBar.show(.sources) }.keyboardShortcut(",")
                Divider()
                Button(strings.text("calendar.today")) { menuBar.show(.today) }.keyboardShortcut("t")
                Button(strings.text("calendar.previous")) { model.moveMonth(-1) }.keyboardShortcut(.leftArrow)
                Button(strings.text("calendar.next")) { model.moveMonth(1) }.keyboardShortcut(.rightArrow)
                Divider()
                Button(model.display.sidebar ? strings.text("calendar.hideSidebar") : strings.text("calendar.showSidebar")) { model.display.sidebar.toggle() }
                    .keyboardShortcut("s", modifiers: [.command, .control])
            }
        }
    }
}
