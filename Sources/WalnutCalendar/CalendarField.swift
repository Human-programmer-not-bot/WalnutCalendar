import SwiftUI

/// NSDatePicker can omit the year entirely for Chinese lunar dates. Each
/// month here is keyed by its start so a leap month is a separate choice.
struct CalendarField: View {
    let title: String
    let strings: L10n
    @Binding var selection: Date
    let time: Bool
    @Environment(\.calendar) private var calendar

    var body: some View {
        if calendar.identifier == .chinese {
            LabeledContent(title) {
                VStack(alignment: .leading, spacing: 5) {
                    lunarFields
                    if time {
                        DatePicker(title, selection: $selection, displayedComponents: .hourAndMinute)
                            .labelsHidden()
                    }
                }
            }
        } else {
            DatePicker(title, selection: $selection, displayedComponents: time ? [.date, .hourAndMinute] : .date)
        }
    }

    private var lunarFields: some View {
        let year = LunarDate.year(of: selection, calendar: calendar)
        let month = calendar.dateInterval(of: .month, for: selection)!.start
        let day = calendar.component(.day, from: selection)
        let days = calendar.range(of: .day, in: .month, for: selection)!
        return HStack(spacing: 4) {
            Picker(strings.text("date.year"), selection: Binding(get: { year }, set: { value in
                selection = LunarDate.changingYear(of: selection, to: value, calendar: calendar)
            })) {
                ForEach((year - 50)...(year + 50), id: \.self) { Text(String($0)).tag($0) }
            }.fixedSize()
            Picker(strings.text("date.month"), selection: Binding(get: { month }, set: {
                selection = LunarDate.replacing(selection, month: $0, day: day, calendar: calendar)
            })) {
                ForEach(LunarDate.months(in: selection, calendar: calendar), id: \.self) { start in
                    Text(LunarDate(start, calendar: calendar, strings: strings).month).tag(start)
                }
            }.frame(minWidth: ["fr", "it", "es", "pt"].contains(strings.languageCode) ? 188 : nil)
            Picker(strings.text("date.day"), selection: Binding(get: { day }, set: {
                selection = LunarDate.replacing(selection, month: month, day: $0, calendar: calendar)
            })) {
                ForEach(days, id: \.self) { value in
                    Text(LunarDate.dayLabel(value, in: strings)).tag(value)
                }
            }.fixedSize()
        }
        .pickerStyle(.menu).labelsHidden()
    }
}
