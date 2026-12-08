import CoreGraphics
import Foundation
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

/// Prepares photos for a note and decodes them for display, with ImageIO (the same on
/// iOS and macOS, and safe off the main thread).
nonisolated enum PhotoStorage {
    /// The longest side of a stored photo, in pixels: sharp on any screen at page width,
    /// and a few hundred kilobytes as JPEG instead of several megabytes.
    static let maxPixelSize = 2048
    static let jpegQuality = 0.8

    /// The picked image, turned upright, scaled down to `maxPixelSize` and saved as JPEG.
    /// nil if it isn't an image ImageIO can read.
    static func prepared(from data: Data) -> Data? {
        guard let image = image(from: data, maxPixelSize: CGFloat(maxPixelSize)) else { return nil }
        return jpeg(image)
    }

    /// The image scaled down so its longest side is at most `maxPixelSize` (never up),
    /// turned upright using its orientation.
    static func image(from data: Data, maxPixelSize: CGFloat) -> CGImage? {
        guard maxPixelSize > 0, let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: Int(maxPixelSize.rounded(.up)),
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    static func jpeg(_ image: CGImage) -> Data? {
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, UTType.jpeg.identifier as CFString, 1, nil)
        else { return nil }
        CGImageDestinationAddImage(destination, image,
                                   [kCGImageDestinationLossyCompressionQuality: jpegQuality] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return output as Data
    }
}

/// A note's photo, as wide as the space, decoded for the size it's shown at.
struct PhotoView: View {
    let data: Data
    /// nil: the photo's full height. Otherwise a taller photo is scaled down to fit it.
    var maxHeight: CGFloat? = nil

    @Environment(\.displayScale) private var displayScale
    @State private var image: CGImage?
    @State private var shownWidth: CGFloat = 0

    private struct RenderKey: Hashable {
        var data: Data
        var width: CGFloat
    }

    var body: some View {
        Group {
            if let image {
                Image(decorative: image, scale: displayScale)
                    .resizable()
                    .scaledToFit()
                    .frame(maxHeight: maxHeight, alignment: .top)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
            } else {
                Color.clear.frame(height: 1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: CGFloat.self) { $0.size.width.rounded() } action: { shownWidth = $0 }
        .accessibilityLabel("Photo")
        .task(id: RenderKey(data: data, width: shownWidth)) {
            guard shownWidth > 0 else { return }
            // Height can't be known before decoding, so allow up to twice the width
            // (portrait photos), at the screen's pixel density.
            image = PhotoStorage.image(from: data, maxPixelSize: shownWidth * displayScale * 2)
        }
    }
}
