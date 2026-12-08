import PencilKit
import SwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// Converts between `PKDrawing` and the `Data` stored on a note.
enum DrawingStorage {
    /// nil for an empty drawing, so a cleared drawing removes it from the note.
    static func data(for drawing: PKDrawing) -> Data? {
        drawing.strokes.isEmpty ? nil : drawing.dataRepresentation()
    }

    /// Renders the drawing's strokes (with a small margin) for the given appearance.
    /// PencilKit adapts ink colors to dark mode, like the canvas does.
    static func image(from data: Data, dark: Bool, scale: CGFloat) -> Image? {
        guard let drawing = try? PKDrawing(data: data), !drawing.strokes.isEmpty else { return nil }
        let rect = drawing.bounds.insetBy(dx: -8, dy: -8)
        #if os(macOS)
        var rendered = NSImage()
        NSAppearance(named: dark ? .darkAqua : .aqua)?.performAsCurrentDrawingAppearance {
            rendered = drawing.image(from: rect, scale: scale)
        }
        return Image(nsImage: rendered)
        #else
        var rendered = UIImage()
        UITraitCollection(userInterfaceStyle: dark ? .dark : .light).performAsCurrent {
            rendered = drawing.image(from: rect, scale: scale)
        }
        return Image(uiImage: rendered)
        #endif
    }
}

/// A note's drawing as a picture, used on cards and in the editor. Works on every
/// platform, the Mac included (which can show drawings but not edit them).
struct DrawingPreview: View {
    let data: Data
    var maxHeight: CGFloat = 160

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.displayScale) private var displayScale
    @State private var image: Image?

    private struct RenderKey: Hashable {
        var data: Data
        var dark: Bool
    }

    var body: some View {
        Group {
            if let image {
                image
                    .resizable()
                    .scaledToFit()
                    .frame(maxHeight: maxHeight)
            } else {
                Color.clear.frame(height: 1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityLabel("Drawing")
        .task(id: RenderKey(data: data, dark: colorScheme == .dark)) {
            image = DrawingStorage.image(from: data, dark: colorScheme == .dark, scale: displayScale)
        }
    }
}
