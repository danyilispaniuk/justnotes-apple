import CoreGraphics
import Foundation
import ImageIO
import Testing
@testable import JustNotes

struct PhotoStorageTests {
    private func image(width: Int, height: Int) throws -> CGImage {
        let context = try #require(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                             bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(srgbRed: 0.2, green: 0.5, blue: 0.8, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return try #require(context.makeImage())
    }

    private func size(of data: Data) throws -> (Int, Int) {
        let source = try #require(CGImageSourceCreateWithData(data as CFData, nil))
        let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        return (image.width, image.height)
    }

    @Test func largePhotoIsScaledDownToTheLimit() throws {
        let original = try #require(PhotoStorage.jpeg(image(width: 4000, height: 1000)))
        let prepared = try #require(PhotoStorage.prepared(from: original))
        let (width, height) = try size(of: prepared)
        #expect(width == PhotoStorage.maxPixelSize)
        #expect(height == 512)
    }

    @Test func smallPhotoIsNotScaledUp() throws {
        let original = try #require(PhotoStorage.jpeg(image(width: 300, height: 200)))
        let prepared = try #require(PhotoStorage.prepared(from: original))
        let (width, height) = try size(of: prepared)
        #expect(width == 300 && height == 200)
    }

    @Test func notAnImageIsRejected() {
        #expect(PhotoStorage.prepared(from: Data("hello".utf8)) == nil)
    }
}
