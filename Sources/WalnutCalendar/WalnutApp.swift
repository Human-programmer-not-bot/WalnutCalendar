import SwiftUI
import Sparkle

private final class AppDelegate: NSObject, NSApplicationDelegate {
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

    var body: some View {
        Button("检查更新…", action: updates.check)
            .disabled(!updates.canCheck)
        Toggle("自动检查更新", isOn: Binding(
            get: { updates.checks },
            set: { updates.updater.automaticallyChecksForUpdates = $0 }
        ))
        Toggle("自动下载并安装更新", isOn: Binding(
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
        Window("胡桃日历", id: "calendar") {
            CalendarView(model: model)
                .environment(\.locale, Locale(identifier: "zh_CN"))
                .environment(\.calendar, Calendar.gregorian)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1040, height: 662)
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(after: .appInfo) {
                if Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") != nil {
                    UpdateMenu(updates: updates)
                }
            }
            CommandGroup(replacing: .newItem) {
                Button("新建日程") { model.add() }.keyboardShortcut("n")
                Button("搜索日程") { model.search = true }.keyboardShortcut("f")
            }
            CommandMenu("日历") {
                Button("显示设置…") { model.showDisplaySettings = true }
                    .keyboardShortcut("d", modifiers: [.command, .shift])
                Button("日历来源与同步…") { model.openSources() }.keyboardShortcut(",")
                Divider()
                Button("今天") { model.select(Date()) }.keyboardShortcut("t")
                Button("上个月") { model.moveMonth(-1) }.keyboardShortcut(.leftArrow)
                Button("下个月") { model.moveMonth(1) }.keyboardShortcut(.rightArrow)
                Divider()
                Button(model.display.sidebar ? "隐藏日程栏" : "显示日程栏") { model.display.sidebar.toggle() }
                    .keyboardShortcut("s", modifiers: [.command, .control])
            }
        }
    }
}
