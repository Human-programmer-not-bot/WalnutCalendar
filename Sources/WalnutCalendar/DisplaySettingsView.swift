import SwiftUI

struct CalendarDisplay: Codable, Equatable {
    var lunar = true
    var festivals = true
    var schedule = true
    var eventDots = true
    var sidebar = true

    // Keep every date on the same baseline, even if only one day has a holiday.
    var dateOffset: CGFloat {
        if lunar { return eventDots ? -0.15 : -0.12 }
        if festivals { return eventDots ? -0.12 : -0.05 }
        return 0
    }
}

struct DisplaySettingsView: View {
    @ObservedObject var model: CalendarModel

    var body: some View {
        VStack(spacing: 0) {
            row("农历", $model.display.lunar)
            row("节日与节气", $model.display.festivals)
            row("休 / 班标记", $model.display.schedule)
            row("活动圆点", $model.display.eventDots)
            row("右侧日程栏", $model.display.sidebar)
            Divider().padding(.horizontal, 8).padding(.vertical, 6)
            Button(action: model.openSources) {
                HStack(spacing: 10) {
                    Image(systemName: model.syncError == nil ? "arrow.triangle.2.circlepath" : "exclamationmark.triangle")
                        .foregroundStyle(model.syncError == nil ? Color(rgb: 0x805a39) : .cinnabar)
                    Text("日历来源与同步")
                    Spacer()
                    Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                }
            }
            .buttonStyle(SettingsRowStyle())
            .help(model.syncError ?? "日历来源与同步 ⌘,")
        }
        .font(.system(size: 14))
        .foregroundStyle(Color.ink)
        .frame(width: 232)
        .padding(8)
        .background(Color(rgb: 0xfff9ef))
    }

    private func row(_ title: String, _ value: Binding<Bool>) -> some View {
        Button { value.wrappedValue.toggle() } label: {
            HStack {
                Text(title)
                Spacer()
                Capsule()
                    .fill(Color(rgb: value.wrappedValue ? 0x97512e : 0xbdb5aa))
                    .frame(width: 30, height: 17)
                    .overlay(alignment: value.wrappedValue ? .trailing : .leading) {
                        Circle().fill(.white)
                            .shadow(color: .black.opacity(0.2), radius: 1, y: 0.5)
                            .padding(2)
                    }
                    .animation(.easeOut(duration: 0.12), value: value.wrappedValue)
            }
        }
        .buttonStyle(SettingsRowStyle())
        .accessibilityRepresentation {
            Toggle(title, isOn: value).toggleStyle(.switch)
        }
    }
}

private struct SettingsRowStyle: ButtonStyle {
    @State private var hovering = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(.horizontal, 10)
            .frame(height: 34)
            .contentShape(Rectangle())
            .background(Color.ink.opacity(configuration.isPressed ? 0.11 : hovering ? 0.06 : 0),
                        in: RoundedRectangle(cornerRadius: 7))
            .onHover { hovering = $0 }
    }
}

// Decode each flag separately so an older or malformed field cannot reset the others.
extension CalendarDisplay {
    init(from decoder: Decoder) throws {
        self.init()
        let values = try decoder.container(keyedBy: CodingKeys.self)
        lunar = (try? values.decode(Bool.self, forKey: .lunar)) ?? lunar
        festivals = (try? values.decode(Bool.self, forKey: .festivals)) ?? festivals
        schedule = (try? values.decode(Bool.self, forKey: .schedule)) ?? schedule
        eventDots = (try? values.decode(Bool.self, forKey: .eventDots)) ?? eventDots
        sidebar = (try? values.decode(Bool.self, forKey: .sidebar)) ?? sidebar
    }
}
