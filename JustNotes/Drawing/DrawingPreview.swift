import PencilKit
import SwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// Converts between `PKDrawing` and the `Data` stored on a note.
enum DrawingStorage {
    /// Width of the drawing page in points, the same on every device. The canvas zooms
    /// this width to fit the screen, and the editor shows drawings at this width too.
    nonisolated static let pageWidth: CGFloat = 768

    /// nil for an empty drawing, so a cleared drawing removes it from the note.
    static func data(for drawing: PKDrawing) -> Data? {
        drawing.strokes.isEmpty ? nil : drawing.dataRepresentation()
    }

    /// The part of the page to show. Cropped: just the strokes with a small margin (cards).
    /// Page width: the whole page width from the left edge, from just above the highest
    /// stroke to just below the lowest, so the drawing keeps its size and place on the page.
    nonisolated static func renderRect(for strokeBounds: CGRect, pageWidth fillsPage: Bool) -> CGRect {
        guard fillsPage else { return strokeBounds.insetBy(dx: -8, dy: -8) }
        let top = max(0, strokeBounds.minY - 16)
        return CGRect(x: 0, y: top,
                      width: max(pageWidth, strokeBounds.maxX + 8),
                      height: strokeBounds.maxY + 16 - top)
    }

    /// The tallest picture rendered in one piece, in pixels. GPUs refuse textures past a
    /// limit (8192 px on the iOS Simulator, 16384 on many devices), so a long drawing is
    /// rendered in strips of at most this height.
    nonisolated static let maxStripPixels: CGFloat = 4096

    /// Pixels per drawing point, so the picture is sharp at the size it's shown and no
    /// bigger: `displayScale` × (shown width ÷ rendered width). Without a known width,
    /// one pixel per screen pixel per point.
    static func renderScale(renderWidth: CGFloat, shownWidth: CGFloat?, displayScale: CGFloat) -> CGFloat {
        guard let shownWidth, shownWidth > 0, renderWidth > 0 else { return displayScale }
        return displayScale * shownWidth / renderWidth
    }

    /// `rect` cut top to bottom into strips that are each at most `maxStripPixels` tall
    /// at `scale`; one strip when it fits.
    nonisolated static func stripRects(for rect: CGRect, scale: CGFloat) -> [CGRect] {
        guard scale > 0, rect.height > 0 else { return [rect] }
        let stripHeight = maxStripPixels / scale
        var strips: [CGRect] = []
        var top = rect.minY
        while top < rect.maxY {
            let height = min(stripHeight, rect.maxY - top)
            strips.append(CGRect(x: rect.minX, y: top, width: rect.width, height: height))
            top += height
        }
        return strips
    }

    /// Renders the drawing for the given appearance, cropped or at page width (see
    /// `renderRect`), sized for `shownWidth` points and cut into strips (see `stripRects`).
    /// Empty for bad data or no strokes. PencilKit adapts ink colors to dark mode, like
    /// the canvas does.
    static func images(from data: Data, dark: Bool, displayScale: CGFloat, shownWidth: CGFloat?,
                       pageWidth fillsPage: Bool = false) -> [Image] {
        guard let drawing = try? PKDrawing(data: data), !drawing.strokes.isEmpty else { return [] }
        let rect = renderRect(for: drawing.bounds, pageWidth: fillsPage)
        let scale = renderScale(renderWidth: rect.width, shownWidth: shownWidth, displayScale: displayScale)
        return stripRects(for: rect, scale: scale).map { strip in
            #if os(macOS)
            var rendered = NSImage()
            NSAppearance(named: dark ? .darkAqua : .aqua)?.performAsCurrentDrawingAppearance {
                rendered = drawing.image(from: strip, scale: scale)
            }
            return Image(nsImage: rendered)
            #else
            var rendered = UIImage()
            UITraitCollection(userInterfaceStyle: dark ? .dark : .light).performAsCurrent {
                rendered = drawing.image(from: strip, scale: scale)
            }
            return Image(uiImage: rendered)
            #endif
        }
    }
}

/// A note's drawing as a picture, used on cards and in the editor. Works on every
/// platform, the Mac included (which can show drawings but not edit them).
struct DrawingPreview: View {
    let data: Data
    /// nil: no limit, the picture takes the height its width needs. Otherwise a taller
    /// drawing is cut off at this height (its top part shows).
    var maxHeight: CGFloat? = 160
    /// Show the whole page width, so the drawing keeps its size relative to the page
    /// (the editor). Otherwise it's cropped to the strokes (cards).
    var fillsPageWidth = false

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.displayScale) private var displayScale
    /// The rendered strips, top to bottom (one for most drawings).
    @State private var strips: [Image] = []
    /// The width the picture is shown at, so it's rendered for that size.
    @State private var shownWidth: CGFloat = 0

    private struct RenderKey: Hashable {
        var data: Data
        var dark: Bool
        var width: CGFloat
    }

    var body: some View {
        Group {
            if strips.isEmpty {
                Color.clear.frame(height: 1)
            } else {
                // Always as wide as the space; the height follows from the width. With a
                // `maxHeight`, a taller drawing shows its top part instead of shrinking
                // into a thin strip.
                VStack(spacing: 0) {
                    ForEach(strips.indices, id: \.self) { index in
                        strips[index]
                            .resizable()
                            .scaledToFit()
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxHeight: maxHeight, alignment: .top)
                .clipped()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: CGFloat.self) { $0.size.width.rounded() } action: { shownWidth = $0 }
        .accessibilityLabel("Drawing")
        .task(id: RenderKey(data: data, dark: colorScheme == .dark, width: shownWidth)) {
            guard shownWidth > 0 else { return }
            strips = DrawingStorage.images(from: data, dark: colorScheme == .dark, displayScale: displayScale,
                                           shownWidth: shownWidth, pageWidth: fillsPageWidth)
        }
    }
}
