#if os(iOS) || os(visionOS)
import PencilKit
import SwiftUI

/// A PencilKit canvas with the system tool picker (pens, eraser, lasso, ruler, colors).
/// With Apple Pencil on iPad, PencilKit's default policy draws with the Pencil and scrolls
/// with a finger (the tool picker can switch on finger drawing); on iPhone a finger draws.
///
/// The page has a fixed width and grows downward as you draw (see `GrowingCanvasView`).
struct DrawingCanvas: UIViewRepresentable {
    let initialDrawing: PKDrawing
    /// Each change of this value clears the canvas.
    var clearRequests = 0
    let onChange: (PKDrawing) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onChange: onChange, clearRequests: clearRequests)
    }

    func makeUIView(context: Context) -> GrowingCanvasView {
        let canvas = GrowingCanvasView()
        canvas.drawing = initialDrawing
        canvas.delegate = context.coordinator
        canvas.drawingPolicy = .default
        canvas.backgroundColor = .clear
        canvas.isOpaque = false
        canvas.alwaysBounceVertical = true
        canvas.showsHorizontalScrollIndicator = false

        let toolPicker = context.coordinator.toolPicker
        toolPicker.addObserver(canvas)
        toolPicker.setVisible(true, forFirstResponder: canvas)
        // The tool picker shows while the canvas is first responder; it must be in a window first.
        DispatchQueue.main.async {
            canvas.becomeFirstResponder()
        }
        return canvas
    }

    func updateUIView(_ canvas: GrowingCanvasView, context: Context) {
        context.coordinator.onChange = onChange
        if clearRequests != context.coordinator.clearRequests {
            context.coordinator.clearRequests = clearRequests
            canvas.drawing = PKDrawing()
            canvas.updateContentSize()
            onChange(canvas.drawing)
        }
    }

    static func dismantleUIView(_ canvas: GrowingCanvasView, coordinator: Coordinator) {
        coordinator.toolPicker.setVisible(false, forFirstResponder: canvas)
        coordinator.toolPicker.removeObserver(canvas)
    }

    final class Coordinator: NSObject, PKCanvasViewDelegate {
        let toolPicker = PKToolPicker()
        var onChange: (PKDrawing) -> Void
        var clearRequests: Int

        init(onChange: @escaping (PKDrawing) -> Void, clearRequests: Int) {
            self.onChange = onChange
            self.clearRequests = clearRequests
        }

        func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
            (canvasView as? GrowingCanvasView)?.updateContentSize()
            onChange(canvasView.drawing)
        }

        func scrollViewDidEndZooming(_ scrollView: UIScrollView, with view: UIView?, atScale scale: CGFloat) {
            (scrollView as? GrowingCanvasView)?.updateContentSize()
        }
    }
}

/// A canvas page of a fixed width (`pageWidth` points, the same on every device) that's
/// zoomed to fit the screen's width, so a drawing made on iPad looks the same on iPhone.
/// Pinch to zoom in up to 4×. The page scrolls only downward and always keeps about one
/// screen of empty space below the lowest stroke, so it grows as you draw.
final class GrowingCanvasView: PKCanvasView {
    static let pageWidth = DrawingStorage.pageWidth
    private var fittedWidth: CGFloat = 0

    override func layoutSubviews() {
        super.layoutSubviews()
        // Fit the page to the width once, and again when the width changes (rotation,
        // iPad multitasking). Zooming changes the layout too, so compare widths.
        guard bounds.width > 0, bounds.width != fittedWidth else { return }
        let isFirstLayout = fittedWidth == 0
        fittedWidth = bounds.width

        let fit = bounds.width / Self.pageWidth
        minimumZoomScale = fit
        maximumZoomScale = fit * 4
        zoomScale = fit
        updateContentSize()
        if isFirstLayout {
            contentOffset = CGPoint(x: 0, y: -adjustedContentInset.top)
        }
    }

    /// Page height (in drawing points): the lowest stroke plus one visible screen,
    /// and at least two screens.
    func updateContentSize() {
        guard zoomScale > 0, bounds.height > 0 else { return }
        let screenHeight = bounds.height / zoomScale
        let lowestStroke = drawing.strokes.isEmpty ? 0 : drawing.bounds.maxY
        let pageHeight = max(screenHeight * 2, lowestStroke + screenHeight)
        contentSize = CGSize(width: Self.pageWidth * zoomScale, height: pageHeight * zoomScale)
    }
}
#endif
