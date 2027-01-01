import SwiftUI

struct TurningMonth: View {
    @ObservedObject var model: CalendarModel
    let scale: CGFloat
    let today: Date
    @Environment(\.displayScale) private var displayScale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var sheets = MonthSheets()
    @State private var visiblePage: CalendarPage?
    @State private var swipe: MonthSwipe?
    @State private var flip: Flip?
    @GestureState private var dragging = false

    private struct Flip {
        let front: CGImage
        let curl: PaperCurl
        let destination: CalendarPage
        var progress: CGFloat = 0
        var tilt: CGFloat = 0.36
        var release: Date?
        var finish = true
        var duration: Double = 0.52

        func position(at now: Date) -> CGFloat {
            guard let release else { return progress }
            let t = min(1, max(0, now.timeIntervalSince(release) / duration))
            let target: CGFloat = finish ? 1 : 0
            if t == 1 { return target }
            let eased = progress == 0 ? t * t * (3 - 2 * t) : 1 - pow(1 - t, 2.4)
            return progress + (target - progress) * eased
        }
    }

    var body: some View {
        GeometryReader { proxy in
            let frame = proxy.frame(in: .global)
            let paper = MonthSheets.Layout.aligned(frame, displayScale: displayScale)
            let layout = MonthSheets.Layout(size: paper.size, scale: scale, displayScale: displayScale, today: today)
            let warmup = flip == nil && !reduceMotion
                ? MonthSheets.Request(layout: layout, page: model.page, revision: model.sheetRevision) : nil
            MonthPage(model: model, scale: scale, today: today, page: visiblePage ?? model.page)
                .frame(width: paper.width, height: paper.height)
                .overlay {
                    if let flip {
                        animation(flip, layout: layout)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                }
                .modifier(Stationery(radius: 16 * scale))
                .background(MonthScrollArea { direction in
                    guard !dragging, canTurn else { return }
                    advance(direction)
                })
                .contentShape(Rectangle())
                .highPriorityGesture(drag(layout: layout))
                .offset(x: paper.minX - frame.minX, y: paper.minY - frame.minY)
                .onChange(of: model.page, initial: true) {
                    // During a release, accumulate navigation in the model. Once
                    // the sheet lands we turn directly to the latest request.
                    guard flip?.release == nil else { return }
                    showRequestedPage(layout: layout)
                }
                .onChange(of: dragging) { _, active in
                    if !active, flip?.release == nil { flip = nil }
                }
                .onChange(of: layout) { reset() }
                .onChange(of: model.display) { reset() }
                .onChange(of: model.configuration.calendar) { reset() }
                .onChange(of: reduceMotion) { reset() }
                .task(id: warmup) {
                    guard let warmup, CurlSurface.Surface.queue != nil else { return }
                    await sheets.prepare(warmup, model: model)
                }
        }
    }

    private func animation(_ turn: Flip, layout: MonthSheets.Layout) -> some View {
        TimelineView(.animation(paused: turn.release == nil)) { clock in
            let progress = turn.position(at: clock.date)
            let landed = turn.release != nil && progress == (turn.finish ? 1 : 0)
            CurlSurface(image: turn.curl.frame(progress: progress, tilt: turn.tilt))
                .onChange(of: landed, initial: true) {
                    guard landed, flip?.release == turn.release else { return }
                    flip = nil
                    showRequestedPage(layout: layout)
                }
        }
        // Cover the live destination while Metal acquires its first drawable.
        .background {
            Image(decorative: turn.front, scale: displayScale).resizable()
        }
    }

    private func reset() {
        flip = nil
        swipe = nil
        visiblePage = model.page
    }

    private var canTurn: Bool {
        !model.jump && !model.search && !model.showSources && !model.showDisplaySettings
            && model.editing == nil && model.error == nil
    }

    private func drag(layout: MonthSheets.Layout) -> some Gesture {
        DragGesture(minimumDistance: 8, coordinateSpace: .local)
            .updating($dragging) { _, value, _ in value = true }
            .onChanged { value in
                guard canTurn, !reduceMotion, flip?.release == nil else { return }
                guard let drag = movement(value, size: layout.size) else { return }
                if flip == nil {
                    let destination = next(drag.direction)
                    flip = makeFlip(from: model.page, to: destination, direction: drag.direction, layout: layout)
                }
                flip?.progress = drag.progress
                flip?.tilt = drag.tilt
            }
            .onEnded { value in
                guard canTurn, let drag = movement(value, size: layout.size) else {
                    if flip?.release == nil { flip = nil }
                    return
                }
                guard var pending = flip, pending.release == nil else {
                    if drag.commits { advance(drag.direction) }
                    return
                }
                pending.finish = drag.commits
                pending.progress = drag.progress
                pending.tilt = drag.tilt
                pending.duration = drag.commits ? 0.16 + 0.33 * (1 - drag.progress) : 0.23
                pending.release = Date()
                flip = pending
                if pending.finish {
                    visiblePage = pending.destination
                    model.show(pending.destination)
                }
            }
    }

    private func movement(_ value: DragGesture.Value, size: CGSize) -> PageDrag? {
        let direction = flip?.release == nil ? flip?.curl.direction : nil
        guard let direction = direction ?? MonthSwipe(x: value.translation.width,
                                                       y: value.translation.height, threshold: 8) else { return nil }
        return PageDrag(direction: direction, size: size, start: value.startLocation,
                        translation: value.translation, velocity: value.velocity)
    }

    private func next(_ direction: MonthSwipe) -> CalendarPage {
        model.page.moving(direction.step, today: today)
    }

    private func advance(_ direction: MonthSwipe) {
        swipe = direction
        model.show(next(direction))
    }

    private func showRequestedPage(layout: MonthSheets.Layout) {
        let to = model.page
        guard let from = visiblePage, from.identifier == to.identifier,
              from.timeZone == to.timeZone, from.month != to.month else {
            reset()
            return
        }
        let step = to.month > from.month ? 1 : -1
        let direction = swipe.flatMap { $0.step == step ? $0 : nil } ?? (step > 0 ? .left : .right)
        swipe = nil
        flip = makeFlip(from: from, to: to, direction: direction, layout: layout)
        flip?.release = Date()
        visiblePage = to
    }

    private func makeFlip(from: CalendarPage, to: CalendarPage, direction: MonthSwipe, layout: MonthSheets.Layout) -> Flip? {
        guard !reduceMotion, CurlSurface.Surface.queue != nil,
              let front = sheets.image(for: from, layout: layout, model: model),
              let underneath = sheets.image(for: to, layout: layout, model: model) else { return nil }
        return Flip(front: front, curl: PaperCurl(front: front, underneath: underneath, direction: direction),
                    destination: to)
    }
}
