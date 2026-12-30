import SwiftUI

private final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Use the signed bundle's artwork even when the Dock has cached an older build.
        guard let url = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
              let icon = NSImage(contentsOf: url), icon.isValid else { return }
        NSApp.applicationIconImage = icon
    }
}

@main
struct WalnutApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var model = CalendarModel(defaults: .standard)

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
