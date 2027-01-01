import SwiftUI

/// A window's three most recently used sheets. Only the page and printed content
/// affect the image. Hover state and the live buttons stay on the interactive view.
@MainActor
final class MonthSheets {
    struct Layout: Equatable {
        let size: CGSize
        let scale: CGFloat
        let displayScale: CGFloat
        let today: Date

        // ImageRenderer rounds fractional dimensions up, while the window
        // rounds each edge to a backing pixel. Use one rect for both surfaces.
        static func aligned(_ frame: CGRect, displayScale: CGFloat) -> CGRect {
            func pixel(_ value: CGFloat) -> CGFloat { (value * displayScale).rounded() / displayScale }
            let x = pixel(frame.minX), y = pixel(frame.minY)
            return CGRect(x: x, y: y, width: pixel(frame.maxX) - x, height: pixel(frame.maxY) - y)
        }
    }

    struct Request: Equatable {
        let layout: Layout
        let page: CalendarPage
        let revision: Int
    }

    private var entries: [(request: Request, image: CGImage)] = []

    func image(for page: CalendarPage, layout: Layout, model: CalendarModel) -> CGImage? {
        let request = Request(layout: layout, page: page, revision: model.sheetRevision)
        if let index = entries.firstIndex(where: { $0.request == request }) {
            let hit = entries.remove(at: index)
            entries.append(hit)
            return hit.image
        }

        let size = layout.size
        guard size.width > 0, size.height > 0 else { return nil }
        let content = MonthPage(model: model, scale: layout.scale, today: layout.today,
                                page: page, printing: true)
            .frame(width: size.width, height: size.height)
            .background(PaperSurface())
            .environment(\.displayScale, layout.displayScale)
            .environment(\.locale, model.strings.locale)
            .environment(\.calendar, model.configuration.calendar)
        let renderer = ImageRenderer(content: content)
        renderer.scale = min(layout.displayScale, 2400 / max(size.width, size.height))
        renderer.isOpaque = true
        guard let image = renderer.cgImage else { return nil }
        if entries.count == 3 { entries.removeFirst() }
        entries.append((request, image))
        return image
    }

    func prepare(_ request: Request, model: CalendarModel) async {
        // ImageRenderer needs the main actor. Debounce resizes, then split the
        // work across run loop turns, giving gestures priority between sheets.
        var front: CGImage?
        for step in [0, 1, -1] {
            try? await Task.sleep(for: .milliseconds(step == 0 ? 65 : 32))
            guard !Task.isCancelled, model.sheetRevision == request.revision,
                  model.page == request.page else { return }
            let page = step == 0 ? request.page : request.page.moving(step, today: request.layout.today)
            let sheet = image(for: page, layout: request.layout, model: model)
            if step == 0 { front = sheet }
            if step == 1, let front, let sheet {
                CurlSurface.Surface.prepare(front: front, underneath: sheet)
            }
        }
    }
}
