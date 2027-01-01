import SwiftUI

struct MonthPage: View {
    @ObservedObject var model: CalendarModel
    let scale: CGFloat
    let today: Date
    let page: CalendarPage
    var printing = false
    @State private var hover: Date?
    private var calendar: Calendar { model.configuration.calendar }

    var body: some View {
        let month = Month(containing: page.month, calendar: calendar)
        let weekdays = model.strings.weekdays(firstWeekday: calendar.firstWeekday)
        let weekends = month.days.prefix(7).map { calendar.isDateInWeekend($0) }
        let notes = month.days.map { model.dayNotes($0) }
        let hasCaptions = notes.contains { !$0.shortAlternate.isEmpty || !$0.festivals.isEmpty }
        let rows = month.days.count / 7
        let range = DateInterval(start: month.days.first!, end: calendar.dateInterval(of: .day, for: month.days.last!)!.end)
        let events = model.agenda.byDay(in: range, calendar: calendar)
        let hasDots = model.display.eventDots && !events.isEmpty
        // Keep numbers on a common baseline, including sparse holiday months.
        let offset: CGFloat = hasCaptions ? (hasDots ? -0.15 : -0.1) : (hasDots ? -0.04 : 0)
        return GeometryReader { proxy in
            let rowHeight = proxy.size.height / (CGFloat(rows) + 0.78)
            let cellWidth = proxy.size.width / 7
            let number = hasCaptions ? min(54 * scale, rowHeight * 0.44, cellWidth * 0.49)
                                     : min(62 * scale, rowHeight * 0.50, cellWidth * 0.55)
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    ForEach(0..<7) { column in
                        Text(weekdays[column])
                            .font(.song(39 * scale).weight(.semibold)).lineLimit(1).minimumScaleFactor(0.75)
                            .foregroundStyle(weekends[column] ? Color.cinnabar : .ink)
                            .frame(width: cellWidth, height: rowHeight * 0.78)
                    }
                }
                ForEach(0..<rows, id: \.self) { row in
                    HStack(spacing: 0) {
                        ForEach(0..<7) { column in
                            let index = row * 7 + column
                            let date = month.days[index]
                            dayCell(date, notes: notes[index], dateOffset: offset, current: month.contains(date),
                                    weekend: weekends[column], events: events[date] ?? [], size: number, height: rowHeight)
                                .frame(width: cellWidth, height: rowHeight)
                        }
                    }
                    .overlay(alignment: .top) {
                        Rectangle().fill(Color(rgb: 0xbda68b).opacity(0.8)).frame(height: 0.8)
                    }
                }
            }
        }
        .padding(.horizontal, 36 * scale)
        .padding(.vertical, 15 * scale)
    }

    @ViewBuilder
    private func dayCell(_ date: Date, notes: DayNotes, dateOffset: CGFloat, current: Bool, weekend: Bool,
                         events: [Appointment], size: CGFloat, height: CGFloat) -> some View {
        let selected = page.selected.map { calendar.isDate(date, inSameDayAs: $0) } ?? false
        let isToday = page.marksToday(date, today: today)
        let color: Color = isToday ? .cream : (!current ? .ink.opacity(0.43) : (weekend ? .cinnabar : .ink))
        let day = calendar.component(.day, from: date)
        let hasCaption = !notes.shortAlternate.isEmpty || !notes.festivals.isEmpty
        let hasDots = model.display.eventDots && !events.isEmpty
        let small = max(11, min(19 * scale, height * 0.177))
        let face = ZStack {
            ZStack {
                if isToday {
                    Lacquer().frame(width: size * 1.27, height: size * 1.27)
                } else if selected || hover == date {
                    Circle().fill(Color.cinnabar.opacity(hover == date ? 0.09 : 0))
                        .overlay(Circle().strokeBorder(selected ? Color(rgb: 0x946838) : .clear, lineWidth: 1.2))
                        .frame(width: size * 1.27, height: size * 1.27)
                }
                Text(String(day)).font(.numeral(size * (isToday ? 0.87 : 1)))
                    .foregroundStyle(color).offset(y: -size * 0.03)
            }
            .offset(y: height * dateOffset)

            if hasCaption {
                caption(notes, current: current, size: small)
                    .padding(.horizontal, 4)
                    .offset(y: height * (dateOffset + 0.383))
            }

            if hasDots {
                HStack(spacing: 3) {
                    ForEach(events.prefix(3)) { event in
                        Circle().fill(event.tag.tint)
                            .frame(width: size * 0.135, height: size * 0.135)
                    }
                }.offset(y: height * (hasCaption ? 0.418 : 0.36))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .topTrailing) {
            if let schedule = notes.schedule, current {
                Text(schedule.badge(in: model.strings))
                    .font(.song(small * (model.strings.isChinese ? 0.87 : 0.75)).weight(.semibold))
                    .foregroundStyle(schedule == .rest ? Color.cinnabar : Color(rgb: 0x576243))
                    .padding(.top, height * 0.075).padding(.trailing, 4 * scale)
            }
        }
        .contentShape(Rectangle())
        if printing {
            face
        } else {
            let strings = model.strings
            let dayLabel = strings.date(date, style: .long)
            let dateLabel = isToday ? strings.text("date.today", dayLabel) : dayLabel
            let details = notes.details
            let label = [dateLabel, details, strings.eventCount(events.count)]
                .filter { !$0.isEmpty }.joined(separator: strings.text("date.separator"))
            Button { model.select(date) } label: { face }
                .buttonStyle(.plain)
                .onHover { inside in
                    if inside { hover = date } else if hover == date { hover = nil }
                }
                .help(details.isEmpty ? dateLabel : details)
                .accessibilityLabel(label)
                .accessibilityAddTraits(selected ? .isSelected : [])
                .contextMenu {
                    Button(strings.text("event.new")) { model.select(date); model.add() }
                    ForEach(events) { event in Button(event.displayTitle(in: strings)) { model.editing = event } }
                }
        }
    }

    private func caption(_ notes: DayNotes, current: Bool, size: CGFloat) -> some View {
        let alternate = Text(notes.shortAlternate).foregroundColor(Color(rgb: 0x765944))
        let separator = notes.shortAlternate.isEmpty || notes.festivals.isEmpty ? "" : "·"
        let holiday = Text(separator + notes.compactFestival).foregroundColor(.cinnabar)
        return Text("\(alternate)\(holiday)")
            .font(model.strings.isChinese ? .song(size) : .system(size: size, design: .serif))
            .allowsTightening(true)
            .lineLimit(1)
            .minimumScaleFactor(0.74)
            .opacity(current ? 1 : 0.48)
    }
}
