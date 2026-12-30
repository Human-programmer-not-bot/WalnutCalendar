import SwiftUI

struct WalnutHeader: View {
    var body: some View {
        LinearGradient(colors: [Color(rgb: 0xffcea0).opacity(0.07), .clear, .black.opacity(0.07)],
                       startPoint: .top, endPoint: .bottom)
            .background(LinearGradient(colors: [.cream.opacity(0.035), .clear, .black.opacity(0.13)],
                                       startPoint: .top, endPoint: .bottom))
    }
}

/// The rounded lip is lit independently of the wood, paper and buttons.
struct WalnutEdge: View {
    let headerHeight: CGFloat
    private static let radius = 26
    private static let caps = EdgeInsets(top: 26, leading: 26, bottom: 26, trailing: 26)
    private static let light = texture(width: 1040, height: 662, mask: false)
    private static let fade = texture(width: 54, height: 54, mask: true)

    var body: some View {
        let rim = RoundedRectangle(cornerRadius: 16, style: .continuous)
        let warm = Color(rgb: 0xffcea0)
        let glow = LinearGradient(colors: [warm.opacity(0.29), warm.opacity(0.12), .clear,
                                            .black.opacity(0.29), .black.opacity(0.67)],
                                  startPoint: .topLeading, endPoint: .bottomTrailing)
        let soft = LinearGradient(colors: [Color(rgb: 0xfff3dc).opacity(0.12), .clear, .black.opacity(0.12)],
                                  startPoint: .topLeading, endPoint: .bottomTrailing)
        ZStack {
            ZStack {
                rim.strokeBorder(glow, lineWidth: 6).blur(radius: 1.9)
                rim.inset(by: 3).strokeBorder(soft, lineWidth: 2).blur(radius: 0.9)
            }
            .clipShape(rim)
            // Carry the grain over the lip, tapering the toolbar seam at both ends.
            Walnut()
                .overlay(alignment: .top) { WalnutHeader().frame(height: headerHeight) }
                .mask(Self.fade.resizable(capInsets: Self.caps))
            Self.light.resizable(capInsets: Self.caps)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    // Render once at 2x. Nine-slice scaling keeps the highlight width and the
    // curvature of the corners fixed while the straight edges stretch.
    private static func texture(width: Int, height: Int, mask: Bool) -> Image {
        let w = width * 2, h = height * 2
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: w * 4, bitsPerPixel: 32)!
        let bytes = bitmap.bitmapData!
        memset(bytes, 0, w * h * 4)

        func shade(_ i: Int, _ j: Int) {
            let x = (Double(i) + 0.5) / 2, y = (Double(j) + 0.5) / 2
            let dx = max(0, Double(radius) - min(x, Double(width) - x))
            let dy = max(0, Double(radius) - min(y, Double(height) - y))
            // Superellipse fitted to the continuous macOS window corner.
            let exponent = 3.18
            let distance = max(0, Double(radius) - pow(pow(dx, exponent) + pow(dy, exponent), 1 / exponent))
            guard distance < 7.5 else { return }
            let p = bytes.advanced(by: (j * w + i) * 4)
            let t = max(0, (distance - 4.6) / 2.9)
            let fade = t * t * (3 - 2 * t)
            if mask {
                memset(p, Int32((255 * (1 - fade)).rounded()), 4)
                return
            }

            let ax = pow(dx, exponent - 1), ay = pow(dy, exponent - 1)
            let length = hypot(ax, ay)
            let nx = ax / length * (i < width ? 1 : -1)
            let ny = ay / length * (j < height ? 1 : -1)
            let tone = lighting(distance: distance, nx: nx, ny: ny,
                                u: x / Double(width), v: y / Double(height)) * (1 - fade)
            let alpha = min(1, abs(tone)) * 255
            p[0] = UInt8(((tone > 0 ? 1 : 0.068) * alpha).rounded())
            p[1] = UInt8(((tone > 0 ? 0.83 : 0.024) * alpha).rounded())
            p[2] = UInt8(((tone > 0 ? 0.62 : 0.009) * alpha).rounded())
            p[3] = UInt8(alpha.rounded())
        }

        for j in 0..<h {
            let span = j < 2 * radius || j >= h - 2 * radius ? width : 15
            for i in 0..<span {
                shade(i, j)
                shade(w - 1 - i, j)
            }
        }
        let image = NSImage(size: NSSize(width: width, height: height))
        image.addRepresentation(bitmap)
        return Image(nsImage: image)
    }

    private static func lighting(distance d: Double, nx: Double, ny: Double, u: Double, v: Double) -> Double {
        func gaussian(_ x: Double) -> Double { exp(-x * x) }
        let key = 0.44 * nx + 0.81 * ny
        let left = max(0, nx) * 0.54 * (0.19 + 0.81 * gaussian((v - 0.16) / 0.52))
        let top = max(0, ny) * 0.86 * (0.3 + 0.7 * gaussian((u - 0.20) / 0.41))
        let angle = acos(1 - pow(max(0, 1 - d / 3.8), 2))
        let glint = 0.43 * (left + top) * gaussian((angle - 0.75) / 0.23)
        let fill = 0.095 * max(key, 0) * sin(angle) * cos(angle)
            + 0.032 * (left + top) * gaussian((d - 2.2) / 2)
        let side = (0.20 + 0.26 * max(0, -key)) * (1 - cos(angle))
            + 0.26 * max(0, -key) * gaussian(d / (3.8 * 0.62))
        let bounce = 0.085 * max(0, -key) * gaussian((angle - 0.83) / 0.26)
        return glint + fill + bounce - side - 0.35 * gaussian(d / 0.43)
    }
}
