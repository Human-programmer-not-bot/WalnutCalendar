import CoreImage
import Foundation

let destination = URL(fileURLWithPath: ".build/AppIcon.iconset")
try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
let source = URL(fileURLWithPath: "design/icon-concepts-2/H-felt.png")
let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
guard let artwork = CIImage(contentsOf: source, options: [.colorSpace: colorSpace]),
      artwork.extent.width == artwork.extent.height, artwork.extent.width >= 1024 else {
    fatalError("Expected a square icon of at least 1024 pixels at \(source.path)")
}
let context = CIContext(options: [.useSoftwareRenderer: true, .workingColorSpace: colorSpace])

func render(_ pixels: Int) throws -> Data {
    // The master includes a transparent margin. Keep the mark a little larger
    // at Finder list sizes so both numerals survive downsampling.
    let edge = CGFloat(pixels)
    let inset = pixels <= 32 ? 0 : (edge * 0.05).rounded()
    let scale = (edge - 2 * inset) / artwork.extent.width
    let canvas = CGRect(x: 0, y: 0, width: edge, height: edge)
    let image = artwork.applyingFilter("CILanczosScaleTransform", parameters: [
        kCIInputScaleKey: scale, kCIInputAspectRatioKey: 1.0
    ]).transformed(by: CGAffineTransform(translationX: inset, y: inset))
      .composited(over: CIImage(color: .clear))
      .cropped(to: canvas)
    precondition(image.extent == canvas)
    guard let data = context.pngRepresentation(of: image, format: .RGBA8, colorSpace: colorSpace) else {
        throw CocoaError(.fileWriteUnknown)
    }
    return data
}

for size in [16, 32, 128, 256, 512] {
    for factor in [1, 2] {
        let file = "icon_\(size)x\(size)" + (factor == 2 ? "@2x.png" : ".png")
        try render(size * factor).write(to: destination.appendingPathComponent(file))
    }
}
