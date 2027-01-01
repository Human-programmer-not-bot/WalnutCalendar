import Testing
import SwiftUI
import CoreImage
@testable import WalnutCalendar

struct PageTurnTests {
    func drag(_ direction: MonthSwipe, x: CGFloat, y: CGFloat, speed: CGFloat = 0) -> PageDrag {
        PageDrag(direction: direction, size: CGSize(width: 720, height: 560),
                 start: CGPoint(x: 680, y: 495), translation: CGSize(width: x, height: y),
                 velocity: CGSize(width: speed, height: 0))
    }

    @Test func pullAndReverse() {
        let start = drag(.left, x: -48, y: 0)
        let middle = drag(.left, x: -295, y: 0)
        #expect(!start.commits)
        #expect(middle.commits)
        #expect(middle.progress > start.progress)
        #expect(drag(.left, x: -295, y: -80).tilt > middle.tilt)
        #expect(drag(.left, x: 20, y: 0).progress == 0)
        #expect(!drag(.left, x: -295, y: 0, speed: 680).commits)
        #expect(drag(.left, x: -48, y: 0, speed: -730).commits)
        #expect(!drag(.left, x: -8, y: 0, speed: -730).commits)
    }

    @Test func allPageEdges() {
        for (side, x, y) in [(MonthSwipe.left, -220, 0), (.right, 220, 0), (.up, 0, -210), (.down, 0, 210)] {
            let pull = drag(side, x: CGFloat(x), y: CGFloat(y))
            #expect(pull.commits)
            #expect(pull.progress > 0 && pull.progress < 1)
        }
    }

    @MainActor @Test func fractionalWindowUsesMatchingBackingPixels() throws {
        let frame = CGRect(x: 14.28, y: 76.28, width: 708.52, height: 560.01)
        let paper = MonthSheets.Layout.aligned(frame, displayScale: 2)
        #expect(paper == CGRect(x: 14.5, y: 76.5, width: 708.5, height: 560))
        let model = CalendarModel(file: URL.temporaryDirectory.appending(path: UUID().uuidString))
        let layout = MonthSheets.Layout(size: paper.size, scale: 0.714, displayScale: 2, today: Date())
        let sheet = try #require(MonthSheets().image(for: model.page, layout: layout, model: model))
        #expect(sheet.width == 1417)
        #expect(sheet.height == 1120)
    }

    @MainActor @Test func cachedSheetsFollowSelectionLayoutAndEvents() throws {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appending(path: "events.json")
        let model = CalendarModel(file: file)
        let day = try #require(Calendar.gregorian.date(from: DateComponents(year: 2026, month: 10, day: 5)))
        let page = CalendarPage(selecting: day)
        let next = page.moving(1, today: day)
        let sheets = MonthSheets()
        let layout = MonthSheets.Layout(size: CGSize(width: 580, height: 454), scale: 0.58,
                                        displayScale: 1, today: day)
        let front = try #require(sheets.image(for: page, layout: layout, model: model))
        let back = try #require(sheets.image(for: next, layout: layout, model: model))
        _ = sheets.image(for: page.moving(-1, today: day), layout: layout, model: model)
        model.show(next)
        #expect(sheets.image(for: page, layout: layout, model: model) === front)
        #expect(sheets.image(for: next, layout: layout, model: model) === back)
        let selected = CalendarPage(selecting: next.month)
        let marked = try #require(sheets.image(for: selected, layout: layout, model: model))
        #expect(marked !== back)
        let retina = MonthSheets.Layout(size: layout.size, scale: layout.scale, displayScale: 2, today: day)
        #expect(sheets.image(for: selected, layout: retina, model: model)?.width == 1160)
        try model.save(Appointment(title: "会议", start: next.month, end: next.month.addingTimeInterval(60)))
        let updated = try #require(sheets.image(for: selected, layout: layout, model: model))
        #expect(updated !== marked)
        model.display.eventDots = false
        let hidden = try #require(sheets.image(for: selected, layout: layout, model: model))
        #expect(hidden !== updated)
        #expect(hidden.dataProvider?.data as Data? != updated.dataProvider?.data as Data?)
        #expect(model.agenda.events.count == 1)
        model.display.alternateCalendar = .off
        #expect(sheets.image(for: selected, layout: layout, model: model) !== hidden)
    }

    @MainActor @Test(arguments: [1, 2])
    func stationaryPaperEdge(scale: Int) throws {
        func render(_ overlay: some View) throws -> NSBitmapImageRep {
            let view = Color.clear.frame(width: 96, height: 72)
                .overlay(overlay)
                .modifier(Stationery(radius: 12))
                .padding(16)
                .background(Color.brown)
                .environment(\.displayScale, CGFloat(scale))
            let renderer = ImageRenderer(content: view)
            renderer.scale = CGFloat(scale)
            return NSBitmapImageRep(cgImage: try #require(renderer.cgImage))
        }

        let idle = try render(Color.clear)
        // A black frame makes even a single pixel of overlap with the rim visible.
        let turning = try render(Color.black)
        #expect(idle.colorAt(x: 64 * scale, y: 52 * scale) != turning.colorAt(x: 64 * scale, y: 52 * scale))
        let inset = 17 * scale // Outer padding plus the one-point paper rim.
        let interior = CGRect(x: inset, y: inset, width: 94 * scale, height: 70 * scale)
        var differences = 0
        for y in 0..<idle.pixelsHigh {
            for x in 0..<idle.pixelsWide where !interior.contains(CGPoint(x: x, y: y)) {
                if idle.colorAt(x: x, y: y) != turning.colorAt(x: x, y: y) { differences += 1 }
            }
        }
        #expect(differences == 0)

        // A shadow from the border itself can darken the paper just inside
        // the rim, where an opaque sheet replaces the live background.
        let sheet = try render(PaperSurface())
        for offset in 0..<(4 * scale) {
            let near = inset + offset
            let farX = idle.pixelsWide - 1 - near
            let farY = idle.pixelsHigh - 1 - near
            for (x, y) in [(near, 52 * scale), (farX, 52 * scale), (64 * scale, near), (64 * scale, farY)] {
                let before = try #require(idle.colorAt(x: x, y: y)?.usingColorSpace(.sRGB))
                let during = try #require(sheet.colorAt(x: x, y: y)?.usingColorSpace(.sRGB))
                #expect(abs(before.brightnessComponent - during.brightnessComponent) < 0.025)
            }
        }
    }

    @MainActor @Test func actualCalendarSheets() throws {
        let calendar = Calendar.gregorian
        let day = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 29)))
        let next = try #require(calendar.date(byAdding: .month, value: 1, to: day))
        let model = CalendarModel(file: URL.temporaryDirectory.appending(path: UUID().uuidString))
        let sheets = MonthSheets()
        let layout = MonthSheets.Layout(size: CGSize(width: 580, height: 454), scale: 0.58,
                                        displayScale: 1, today: day)
        let front = try #require(sheets.image(for: CalendarPage(browsing: day, today: day), layout: layout, model: model))
        let target = try #require(sheets.image(for: CalendarPage(browsing: next, today: day), layout: layout, model: model))
        let context = CIContext()
        for direction in [MonthSwipe.left, .right, .up, .down] {
            let curl = PaperCurl(front: front, underneath: target, direction: direction)
            #expect(curl.frame(progress: 0, tilt: 0.42) === curl.front)
            #expect(curl.frame(progress: 1, tilt: 0.42) === curl.underneath)
            let halfway = curl.frame(progress: 0.42, tilt: 0.42)
            #expect(halfway.extent == curl.front.extent)
            #expect(context.createCGImage(halfway, from: halfway.extent) != nil)
        }
    }
}
