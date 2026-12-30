import AppKit
import QuartzCore

let source = URL(fileURLWithPath: "design/icon-concepts-2/H-felt.png")
guard let artwork = NSImage(contentsOf: source)?.cgImage(forProposedRect: nil, context: nil, hints: nil),
      artwork.width == 1254, artwork.height == 1254 else {
    fatalError("Expected the 1254 × 1254 H-felt master at \(source.path)")
}

func bitmap(_ pixels: Int) -> CGContext {
    CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
              space: CGColorSpace(name: CGColorSpace.sRGB)!,
              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
}

// Icon Composer adds its own mask and margins. Only the legacy ICNS needs
// rounded corners and an inset baked into the image.
func calendarIcon(fullBleed: Bool) -> CGImage {
    let context = bitmap(fullBleed ? 1024 : 2048)
    let face = CALayer()
    face.bounds = CGRect(x: 0, y: 0, width: 824, height: 824)
    if fullBleed {
        let scale = 1024 / face.bounds.width
        context.scaleBy(x: scale, y: scale)
    } else {
        context.scaleBy(x: 2, y: 2)
        context.translateBy(x: 100, y: 100)
        face.cornerRadius = 185.4
        face.cornerCurve = .continuous
    }
    face.masksToBounds = true
    face.backgroundColor = CGColor(red: 0.91, green: 0.85, blue: 0.76, alpha: 1)
    face.render(in: context)

    // Extend the green binding behind the rings without obscuring the felt.
    context.setBlendMode(.sourceAtop)
    let greens = [CGColor(red: 0.31, green: 0.43, blue: 0.08, alpha: 1),
                  CGColor(red: 0.52, green: 0.64, blue: 0.18, alpha: 1)]
    let binding = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                             colors: greens as CFArray, locations: nil)!
    context.drawLinearGradient(binding, start: CGPoint(x: 0, y: 490), end: CGPoint(x: 0, y: 824), options: [])

    // Source frame in pixels, measured from the lower left of the H master.
    let crop = CGRect(x: 72, y: 24, width: 1098, height: 1210)
    context.scaleBy(x: face.bounds.width / crop.width, y: face.bounds.height / crop.height)
    context.interpolationQuality = .high
    context.draw(artwork, in: CGRect(x: -crop.minX, y: -crop.minY, width: CGFloat(artwork.width), height: CGFloat(artwork.height)))
    return context.makeImage()!
}

func writePNG(_ image: CGImage, to url: URL) throws {
    let rep = NSBitmapImageRep(cgImage: image)
    guard let png = rep.representation(using: .png, properties: [:]) else {
        throw CocoaError(.fileWriteUnknown)
    }
    try png.write(to: url)
}

if CommandLine.arguments.count == 2 {
    try writePNG(calendarIcon(fullBleed: true), to: URL(fileURLWithPath: CommandLine.arguments[1]))
    exit(0)
}

let destination = URL(fileURLWithPath: ".build/AppIcon.iconset")
try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
let master = calendarIcon(fullBleed: false)
for size in [16, 32, 128, 256, 512] {
    for factor in [1, 2] {
        let pixels = size * factor
        let context = bitmap(pixels)
        context.interpolationQuality = .high
        context.draw(master, in: CGRect(x: 0, y: 0, width: pixels, height: pixels))
        let file = "icon_\(size)x\(size)" + (factor == 2 ? "@2x.png" : ".png")
        try writePNG(context.makeImage()!, to: destination.appendingPathComponent(file))
    }
}
