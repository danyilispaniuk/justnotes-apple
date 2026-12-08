import CoreGraphics
import Foundation
import ImageIO
import PencilKit
import UniformTypeIdentifiers
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// Turns a note's drawing into a PNG for the Markdown export: the strokes with a small
/// margin, on white, in light mode, so the picture reads well in any Markdown viewer.
/// Safe to call off the main thread (the export writes in the background).
nonisolated enum DrawingPNG {
    /// Pixels per drawing point, for a sharp picture on Retina screens.
    static let scale: CGFloat = 2
    /// The longest side of the whole PNG, in pixels. A very long drawing is scaled down to
    /// fit, so the file stays a reasonable size.
    static let maxPixelSide: CGFloat = 16384

    /// PNG data, or nil for bad data or a drawing without strokes.
    static func render(_ data: Data) -> Data? {
        guard let drawing = try? PKDrawing(data: data), !drawing.strokes.isEmpty else { return nil }
        let rect = DrawingStorage.renderRect(for: drawing.bounds, pageWidth: false)
        guard rect.width > 0, rect.height > 0 else { return nil }
        let scale = min(Self.scale, maxPixelSide / rect.width, maxPixelSide / rect.height)
        let width = Int((rect.width * scale).rounded(.up))
        let height = Int((rect.height * scale).rounded(.up))

        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: 0, space: colorSpace,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))

        // PencilKit renders through the GPU, which can't make one tall picture (see
        // `DrawingStorage.stripRects`), so render strips and stitch them on the CPU.
        // Core Graphics counts y from the bottom.
        for strip in DrawingStorage.stripRects(for: rect, scale: scale) {
            guard let image = stripImage(of: drawing, in: strip, scale: scale) else { continue }
            let top = (strip.minY - rect.minY) * scale
            let stripHeight = strip.height * scale
            context.draw(image, in: CGRect(x: 0, y: CGFloat(height) - top - stripHeight,
                                           width: strip.width * scale, height: stripHeight))
        }

        guard let image = context.makeImage() else { return nil }
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, UTType.png.identifier as CFString, 1, nil)
        else { return nil }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return output as Data
    }

    /// One strip in light mode (PencilKit adapts ink colors to the current appearance).
    private static func stripImage(of drawing: PKDrawing, in rect: CGRect, scale: CGFloat) -> CGImage? {
        var result: CGImage?
        #if os(macOS)
        NSAppearance(named: .aqua)?.performAsCurrentDrawingAppearance {
            result = drawing.image(from: rect, scale: scale)
                .cgImage(forProposedRect: nil, context: nil, hints: nil)
        }
        #else
        UITraitCollection(userInterfaceStyle: .light).performAsCurrent {
            result = drawing.image(from: rect, scale: scale).cgImage
        }
        #endif
        return result
    }
}
