import SwiftUI

@main
struct WalnutApp: App {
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
                Button("日历来源与同步…") { model.showSources = true }.keyboardShortcut(",")
                Divider()
                Button("今天") { model.select(Date()) }.keyboardShortcut("t")
                Button("上个月") { model.moveMonth(-1) }.keyboardShortcut(.leftArrow)
                Button("下个月") { model.moveMonth(1) }.keyboardShortcut(.rightArrow)
                Divider()
                Button(model.sidebar ? "隐藏日程栏" : "显示日程栏") { model.sidebar.toggle() }
                    .keyboardShortcut("s", modifiers: [.command, .control])
            }
        }
    }
}
