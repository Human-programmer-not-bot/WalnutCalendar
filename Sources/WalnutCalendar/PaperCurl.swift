import CoreImage.CIFilterBuiltins
import MetalKit
import SwiftUI

// Distances are in the paper's local coordinates, with the origin at the upper left.
struct PageDrag {
    let direction: MonthSwipe
    let progress: CGFloat
    let tilt: CGFloat
    let commits: Bool

    init(direction: MonthSwipe, size: CGSize, start: CGPoint, translation: CGSize, velocity: CGSize) {
        self.direction = direction
        let horizontal = direction.horizontal
        let length = max(1, horizontal ? size.width : size.height)
        let breadth = max(1, horizontal ? size.height : size.width)
        let origin = horizontal ? start.x : start.y
        let along = horizontal ? translation.width : translation.height
        let across = horizontal ? translation.height : translation.width
        let speed = -CGFloat(direction.step) * (horizontal ? velocity.width : velocity.height)
        let distance = max(0, -CGFloat(direction.step) * along)
        let available = direction.step > 0 ? origin : length - origin
        let travel = max(length * 0.52, available)
        progress = min(0.98, distance / (travel * 1.12))

        // Peel the corner nearest the pointer. Pulling across the main axis steers the fold.
        let offset = (horizontal ? start.y : start.x) / breadth - 0.5
        tilt = min(0.74, max(-0.74, offset * 1.18 - across / breadth * 0.88))
        commits = distance >= 32 && speed > -540 &&
            (progress >= 0.24 || speed > 550 || distance >= min(length * 0.20, 130))
    }
}

struct PaperCurl {
    let front: CIImage
    let underneath: CIImage
    let reverse: CIImage
    let direction: MonthSwipe

    init(front: CGImage, underneath: CGImage, direction: MonthSwipe) {
        self.front = CIImage(cgImage: front)
        self.underneath = CIImage(cgImage: underneath)
        self.direction = direction
        // A thin sheet transmits just a trace of the ink printed on its other side.
        let paper = CIImage(color: CIColor(red: 0.979, green: 0.941, blue: 0.876, alpha: 0.86))
        reverse = paper.cropped(to: self.front.extent).composited(over: self.front)
    }

    func frame(progress: CGFloat, tilt: CGFloat) -> CIImage {
        if progress <= 0 { return front }
        if progress >= 1 { return underneath }
        let bounds = front.extent
        let shortEdge = min(bounds.width, bounds.height)
        let lift = sin(.pi * progress)
        let angle: CGFloat
        switch direction {
        case .left: angle = .pi - tilt
        case .right: angle = tilt
        case .up: angle = .pi / 2 + tilt
        case .down: angle = -.pi / 2 - tilt
        }

        let curl = CIFilter.pageCurlWithShadowTransition()
        curl.inputImage = front
        curl.targetImage = underneath
        curl.backsideImage = reverse
        curl.extent = bounds
        curl.shadowExtent = bounds
        curl.angle = Float(angle)
        curl.time = Float(progress)
        curl.radius = Float(shortEdge * (0.035 + lift * 0.108))
        curl.shadowSize = Float(0.2 + lift * 0.55)
        curl.shadowAmount = 0.86
        return curl.outputImage?.cropped(to: bounds) ?? (progress < 0.5 ? front : underneath)
    }
}

// Draw directly into the window's Metal drawable. No image readback during a drag.
struct CurlSurface: NSViewRepresentable {
    let image: CIImage

    final class Surface: MTKView {
        nonisolated static let queue = MTLCreateSystemDefaultDevice()?.makeCommandQueue()
        nonisolated static let context = queue.map { CIContext(mtlCommandQueue: $0, options: [.cacheIntermediates: false]) }
        static let space = CGColorSpace(name: CGColorSpace.sRGB)!
        private static var prepared = false
        var frameImage: CIImage?

        static func prepare(front: CGImage, underneath: CGImage) {
            guard !prepared, queue != nil else { return }
            prepared = true
            // Compile the curl kernels once without blocking the first gesture.
            Task.detached(priority: .utility) {
                guard let context else { return }
                let curl = PaperCurl(front: front, underneath: underneath, direction: .left)
                let image = curl.frame(progress: 0.5, tilt: 0.36)
                let spec = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm,
                    width: front.width, height: front.height, mipmapped: false)
                spec.usage = [.renderTarget, .shaderWrite, .shaderRead]
                guard let texture = queue?.device.makeTexture(descriptor: spec) else { return }
                let target = CIRenderDestination(mtlTexture: texture, commandBuffer: nil)
                try? context.prepareRender(image, from: image.extent, to: target, at: .zero)
            }
        }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func draw(_ dirtyRect: NSRect) {
            guard let source = frameImage, let context = Self.context,
                  let command = Self.queue?.makeCommandBuffer(), let drawable = currentDrawable else { return }
            let size = CGSize(width: drawable.texture.width, height: drawable.texture.height)
            let transform = CGAffineTransform(scaleX: size.width / source.extent.width,
                                              y: size.height / source.extent.height)
            let output = source.transformed(by: transform)
            context.render(output, to: drawable.texture, commandBuffer: command,
                           bounds: CGRect(origin: .zero, size: size), colorSpace: Self.space)
            command.present(drawable)
            command.commit()
        }
    }

    func makeNSView(context: Context) -> Surface {
        let view = Surface(frame: .zero, device: Surface.queue?.device)
        view.isPaused = true
        view.enableSetNeedsDisplay = true
        view.framebufferOnly = false
        view.colorspace = Surface.space
        return view
    }

    func updateNSView(_ view: Surface, context: Context) {
        view.frameImage = image
        view.needsDisplay = true
    }
}
