import SwiftUI

struct MonthPage: View {
    @ObservedObject var model: CalendarModel
    let scale: CGFloat
    let today: Date
    let page: CalendarPage
    var printing = false
    @State private var hover: Date?
    private let calendar = Calendar.gregorian

    var body: some View {
        let month = Month(containing: page.month, calendar: calendar)
        let rows = month.days.count / 7
        let range = DateInterval(start: month.days.first!, end: calendar.date(byAdding: .day, value: 1, to: month.days.last!)!)
        let agenda = Agenda(events: model.agenda.events.filter { $0.overlaps(range) })
        return GeometryReader { proxy in
            let rowHeight = proxy.size.height / (CGFloat(rows) + 0.78)
            let cellWidth = proxy.size.width / 7
            let number = min(54 * scale, rowHeight * 0.44, cellWidth * 0.49)
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    ForEach(0..<7) { column in
                        Text(Calendar.weekdays[column])
                            .font(.song(39 * scale).weight(.semibold))
                            .foregroundStyle(column >= 5 ? Color.cinnabar : .ink)
                            .frame(width: cellWidth, height: rowHeight * 0.78)
                    }
                }
                ForEach(0..<rows, id: \.self) { row in
                    HStack(spacing: 0) {
                        ForEach(0..<7) { column in
                            let date = month.days[row * 7 + column]
                            dayCell(date, current: month.contains(date), weekend: column >= 5,
                                    events: agenda.events(on: date), size: number, height: rowHeight)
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
    private func dayCell(_ date: Date, current: Bool, weekend: Bool, events: [Appointment], size: CGFloat, height: CGFloat) -> some View {
        let selected = page.selected.map { calendar.isDate(date, inSameDayAs: $0) } ?? false
        let isToday = page.marksToday(date, today: today)
        let color: Color = isToday ? .cream : (!current ? .ink.opacity(0.43) : (weekend ? .cinnabar : .ink))
        let day = calendar.component(.day, from: date)
        let notes = model.dayNotes(date)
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
            .offset(y: -height * 0.15)

            caption(notes, current: current, size: small)
                .padding(.horizontal, 4)
                .offset(y: height * 0.233)

            if !events.isEmpty {
                HStack(spacing: 3) {
                    ForEach(events.prefix(3)) { event in
                        Circle().fill(event.tag.tint)
                            .frame(width: size * 0.135, height: size * 0.135)
                    }
                }.offset(y: height * 0.418)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .topTrailing) {
            if let schedule = notes.schedule, current {
                Text(schedule.rawValue).font(.song(small * 0.87).weight(.semibold))
                    .foregroundStyle(schedule == .rest ? Color.cinnabar : Color(rgb: 0x576243))
                    .padding(.top, height * 0.075).padding(.trailing, 4 * scale)
            }
        }
        .contentShape(Rectangle())
        if printing {
            face
        } else {
            Button { model.select(date) } label: { face }
                .buttonStyle(.plain)
                .onHover { inside in
                    if inside { hover = date } else if hover == date { hover = nil }
                }
                .help(notes.details)
                .accessibilityLabel((isToday ? "今天，" : "") + date.formatted(date: .long, time: .omitted) + "，\(notes.details)，\(events.count) 项日程")
                .accessibilityAddTraits(selected ? .isSelected : [])
                .contextMenu {
                    Button("新建日程") { model.select(date); model.add() }
                    ForEach(events) { event in Button(event.title) { model.editing = event } }
                }
        }
    }

    private func caption(_ notes: DayNotes, current: Bool, size: CGFloat) -> some View {
        let lunar = Text(notes.shortLunar).foregroundColor(Color(rgb: 0x765944))
        let holiday = notes.festivals.isEmpty ? "" : "·" + notes.compactFestival
        return (lunar + Text(holiday).foregroundColor(.cinnabar))
            .font(.song(size))
            .lineLimit(1)
            .minimumScaleFactor(0.74)
            .opacity(current ? 1 : 0.48)
    }
}
