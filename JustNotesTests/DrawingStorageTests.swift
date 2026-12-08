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
        #expect(DrawingStorage.image(from: data, dark: false, scale: 1) != nil)
    }

    @Test func badDataHasNoImage() {
        #expect(DrawingStorage.image(from: Data([1, 2, 3]), dark: false, scale: 1) == nil)
    }
}
