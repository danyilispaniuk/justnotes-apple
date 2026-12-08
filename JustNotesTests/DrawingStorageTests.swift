import Foundation
import PencilKit
import Testing
@testable import JustNotes

struct DrawingStorageTests {
    @Test func emptyDrawingIsStoredAsNil() {
        #expect(DrawingStorage.data(for: PKDrawing()) == nil)
    }

    @Test func drawingSurvivesTheRoundTrip() throws {
        let points = [CGPoint(x: 10, y: 10), CGPoint(x: 60, y: 40), CGPoint(x: 120, y: 20)].map {
            PKStrokePoint(location: $0, timeOffset: 0, size: CGSize(width: 4, height: 4),
                          opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
        }
        let stroke = PKStroke(ink: PKInk(.pen, color: .black), path: PKStrokePath(controlPoints: points, creationDate: .now))
        let drawing = PKDrawing(strokes: [stroke])

        let data = try #require(DrawingStorage.data(for: drawing))
        let loaded = try PKDrawing(data: data)

        #expect(loaded.strokes.count == 1)
        #expect(DrawingStorage.images(from: data, dark: false, displayScale: 1, shownWidth: nil).count == 1)
    }

    @Test func croppedRectHugsTheStrokes() {
        let rect = DrawingStorage.renderRect(for: CGRect(x: 100, y: 200, width: 50, height: 40), pageWidth: false)
        #expect(rect == CGRect(x: 92, y: 192, width: 66, height: 56))
    }

    /// The editor shows the whole page width, so a drawing keeps its size and place on the page.
    @Test func pageWidthRectKeepsThePageWidthAndLeftEdge() {
        let rect = DrawingStorage.renderRect(for: CGRect(x: 100, y: 200, width: 50, height: 40), pageWidth: true)
        #expect(rect == CGRect(x: 0, y: 184, width: DrawingStorage.pageWidth, height: 72))
    }

    @Test func pageWidthRectGrowsForStrokesPastThePageEdge() {
        let rect = DrawingStorage.renderRect(for: CGRect(x: 700, y: 5, width: 200, height: 10), pageWidth: true)
        #expect(rect.minX == 0 && rect.minY == 0)
        #expect(rect.width == 908)
    }

    /// A page-width drawing shown 384 pt wide on a 3× iPhone is rendered at 1.5 pixels
    /// per point, not 3: half the width in pixels, a quarter of the memory.
    @Test func rendersForTheShownWidth() {
        #expect(DrawingStorage.renderScale(renderWidth: 768, shownWidth: 384, displayScale: 3) == 1.5)
        #expect(DrawingStorage.renderScale(renderWidth: 768, shownWidth: nil, displayScale: 2) == 2)
        #expect(DrawingStorage.renderScale(renderWidth: 0, shownWidth: 384, displayScale: 3) == 3)
    }

    @Test func shortDrawingIsOneStrip() {
        let rect = CGRect(x: 0, y: 10, width: 768, height: 500)
        #expect(DrawingStorage.stripRects(for: rect, scale: 2) == [rect])
    }

    /// The crash on iPhone: a long drawing became one picture taller than the GPU allows.
    /// Now no strip is taller than `maxStripPixels`, and the strips cover the drawing exactly.
    @Test func longDrawingIsCutIntoStripsUnderTheLimit() {
        let rect = CGRect(x: 0, y: 40, width: 768, height: 5292) // 15876 px at 3×
        let strips = DrawingStorage.stripRects(for: rect, scale: 3)
        #expect(strips.count == 4)
        #expect(strips.allSatisfy { $0.height * 3 <= DrawingStorage.maxStripPixels + 0.001 })
        #expect(strips.first?.minY == rect.minY)
        #expect(abs((strips.last?.maxY ?? 0) - rect.maxY) < 0.001)
        #expect(zip(strips, strips.dropFirst()).allSatisfy { abs($0.maxY - $1.minY) < 0.001 })
    }

    @Test func badDataHasNoImage() {
        #expect(DrawingStorage.images(from: Data([1, 2, 3]), dark: false, displayScale: 1, shownWidth: nil).isEmpty)
    }
}
