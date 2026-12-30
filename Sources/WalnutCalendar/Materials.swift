import SwiftUI

extension Color {
    init(rgb: Int) {
        self.init(.sRGB, red: Double(rgb >> 16 & 255) / 255,
                  green: Double(rgb >> 8 & 255) / 255, blue: Double(rgb & 255) / 255)
    }
    static let ink = Color(rgb: 0x321c12)
    static let cream = Color(rgb: 0xfff0d7)
    static let cinnabar = Color(rgb: 0xa03018)
    static let gold = Color(rgb: 0xf3c478)
}

extension Font {
    static func song(_ size: CGFloat) -> Font { .custom("Songti SC", size: size) }
    static func numeral(_ size: CGFloat) -> Font { .custom("TimesNewRomanPSMT", size: size) }
}

extension Tag {
    var tint: Color {
        switch self {
        case .amber: Color(rgb: 0xcf8b36)
        case .moss: Color(rgb: 0x808947)
        case .red: Color(rgb: 0xb64b2c)
        case .blue: Color(rgb: 0x5286a4)
        case .plum: Color(rgb: 0x9c6781)
        }
    }
}

struct Walnut: View {
    private static let grain: NSImage = {
        // Native SwiftPM's Bundle.module only searches the executable's build directory
        // and the app root. Prefer the bundle embedded in Contents/Resources.
        let packaged = Bundle.main.url(forResource: "WalnutCalendar_WalnutCalendar", withExtension: "bundle")
        let resources = packaged.flatMap(Bundle.init(url:)) ?? Bundle.module
        return NSImage(contentsOf: resources.url(forResource: "Walnut", withExtension: "png")!)!
    }()
    var body: some View {
        Image(nsImage: Self.grain).resizable()
            .overlay(LinearGradient(colors: [.gold.opacity(0.06), .clear, .black.opacity(0.20)],
                                    startPoint: .topLeading, endPoint: .bottomTrailing))
            .saturation(1.09)
            .brightness(0.044)
            .accessibilityHidden(true)
    }
}

struct PaperSurface: View {
    // A small tile of fine, slightly correlated fibers gives paper a matte surface.
    private static let fibers: NSImage = {
        let n = 512
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: n, pixelsHigh: n,
            bitsPerSample: 8, samplesPerPixel: 1, hasAlpha: false, isPlanar: false,
            colorSpaceName: .deviceWhite, bytesPerRow: n, bitsPerPixel: 8)!
        let bytes = bitmap.bitmapData!
        var seed: UInt64 = 8301
        for i in 0..<(n*n) {
            seed = seed &* 6364136223846793005 &+ 1
            let sample = Int(seed >> 56)
            bytes[i] = UInt8(i > n ? (sample * 4 + Int(bytes[i-1]) * 3 + Int(bytes[i-n])) / 8 : sample)
        }
        let image = NSImage(size: NSSize(width: 320, height: 320))
        image.addRepresentation(bitmap)
        return image
    }()
    var radius: CGFloat = 0
    var body: some View {
        let page = RoundedRectangle(cornerRadius: radius, style: .continuous)
        page.fill(LinearGradient(colors: [Color(rgb: 0xf8f1e7), Color(rgb: 0xfff9f0),
                                           Color(rgb: 0xf7efe1)], startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay(page.fill(ImagePaint(image: Image(nsImage: Self.fibers))).opacity(0.076))
    }
}

struct Stationery: ViewModifier {
    let radius: CGFloat
    private let rim: CGFloat = 1

    func body(content: Content) -> some View {
        let page = RoundedRectangle(cornerRadius: radius, style: .continuous)
        // Keep the rim on the stationary stack, outside both the live and curled sheets.
        content
            .clipShape(page.inset(by: rim))
            .background(stack(page))
    }

    private func stack(_ page: RoundedRectangle) -> some View {
        ZStack {
            ForEach([4, 3, 2, 1], id: \.self) { layer in
                page.fill(Color(rgb: 0xe7d5b8))
                    .overlay(page.strokeBorder(.white.opacity(0.75), lineWidth: 0.7))
                    .shadow(color: .ink.opacity(0.60), radius: 0.45, y: 0.8)
                    .offset(y: CGFloat(layer) * 2.25)
            }
            PaperSurface(radius: radius)
                .overlay(page.strokeBorder(.white.opacity(0.85), lineWidth: rim))
                // Cast one shadow from the sheet silhouette. Shadowing the stroke
                // separately leaves a dark band inside the live paper.
                .compositingGroup()
                .shadow(color: .ink.opacity(0.8), radius: 1, y: 1)
        }
        .compositingGroup()
        .shadow(color: .black.opacity(0.54), radius: 4, x: 1, y: 4)
        .accessibilityHidden(true)
    }
}

struct Lacquer: View {
    var body: some View {
        Circle().fill(LinearGradient(colors: [Color(rgb: 0xcf5431), .cinnabar, Color(rgb: 0x721806)],
                                    startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay(Circle().strokeBorder(Color(rgb: 0x711f0b), lineWidth: 0.7))
            .overlay(Circle().inset(by: 1).strokeBorder(
                LinearGradient(colors: [.cream.opacity(0.85), .clear, .black.opacity(0.25)],
                               startPoint: .top, endPoint: .bottom), lineWidth: 0.9))
            .shadow(color: .ink.opacity(0.38), radius: 2, y: 2)
    }
}

struct Stud: View {
    let tag: Tag
    var size: CGFloat = 9
    var body: some View {
        Circle().fill(tag.tint)
            .overlay(LinearGradient(colors: [.white.opacity(0.42), .clear, .black.opacity(0.26)],
                                    startPoint: .top, endPoint: .bottom).clipShape(Circle()))
            .overlay(Circle().strokeBorder(Color.cream.opacity(0.55), lineWidth: 0.6))
            .shadow(color: .black.opacity(0.45), radius: 0.7, y: 1)
            .frame(width: size, height: size)
    }
}
