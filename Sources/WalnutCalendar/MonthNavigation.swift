import SwiftUI

enum MonthSwipe: Equatable {
    case left, right, up, down

    init?(x: CGFloat, y: CGFloat, threshold: CGFloat) {
        guard max(abs(x), abs(y)) >= threshold else { return nil }
        if abs(x) > abs(y) {
            self = x < 0 ? .left : .right
        } else {
            self = y < 0 ? .up : .down
        }
    }

    var step: Int {
        self == .left || self == .up ? 1 : -1
    }

    var horizontal: Bool { self == .left || self == .right }

}

struct MonthScroll {
    private var x: CGFloat = 0
    private var y: CGFloat = 0
    private var turned = false
    private var last: TimeInterval = -.infinity

    mutating func feed(x dx: CGFloat, y dy: CGFloat, time: TimeInterval, phase: NSEvent.Phase,
                       momentum: NSEvent.Phase, precise: Bool) -> MonthSwipe? {
        // Trackpads send a second stream of events as the scroll decelerates.
        guard momentum.isEmpty else { return nil }
        if phase.contains(.began) || (phase.isEmpty && time - last > 0.22) {
            self = MonthScroll()
        }
        last = time
        guard !turned, !phase.contains(.cancelled), !phase.contains(.mayBegin) else { return nil }
        x += dx
        y += dy
        let swipe = MonthSwipe(x: x, y: y, threshold: precise ? 42 : 1)
        turned = swipe != nil
        return swipe
    }
}

// Observe only scrolls over the paper, leaving its buttons and the agenda's scroll view intact.
struct MonthScrollArea: NSViewRepresentable {
    var turn: (MonthSwipe) -> Void

    final class Area: NSView {
        var turn: ((MonthSwipe) -> Void)?
        private var monitor: Any?
        private var scroll = MonthScroll()

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stop()
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
                guard let self, let window = self.window, event.window === window,
                      window.attachedSheet == nil, self.bounds.contains(self.convert(event.locationInWindow, from: nil))
                else { return event }
                if let swipe = self.scroll.feed(x: event.scrollingDeltaX, y: event.scrollingDeltaY,
                                                 time: event.timestamp, phase: event.phase,
                                                 momentum: event.momentumPhase, precise: event.hasPreciseScrollingDeltas) {
                    self.turn?(swipe)
                }
                return nil
            }
        }

        func stop() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
        }
    }

    func makeNSView(context: Context) -> Area { Area() }
    func updateNSView(_ view: Area, context: Context) { view.turn = turn }
    static func dismantleNSView(_ view: Area, coordinator: ()) { view.stop() }
}
