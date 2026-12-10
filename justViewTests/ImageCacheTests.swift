import CoreGraphics
import XCTest
@testable import justView

final class ImageCacheTests: XCTestCase {
    func testEvictionRespectsByteLimit() {
        let cache = ImageCache(byteLimit: 1000)
        let urlA = URL(fileURLWithPath: "/a")
        let urlB = URL(fileURLWithPath: "/b")
        cache.insert(makeImage(bytes: 600, full: false), for: urlA)
        cache.insert(makeImage(bytes: 600, full: false), for: urlB)
        XCTAssertLessThanOrEqual(cache.totalBytesForTesting(), 1000)
    }

    func testFullResolutionIsDroppedFirstThenLeastRecentlyUsed() {
        let cache = ImageCache(byteLimit: 2000)
        let a = URL(fileURLWithPath: "/a")
        let b = URL(fileURLWithPath: "/b")
        let c = URL(fileURLWithPath: "/c")
        cache.insert(makeImage(bytes: 600, full: false), for: a)
        cache.insert(makeImage(bytes: 600, full: true), for: a)
        cache.insert(makeImage(bytes: 600, full: false), for: b)

        cache.insert(makeImage(bytes: 600, full: false), for: c)
        XCTAssertFalse(cache.hasFull(for: a))
        XCTAssertEqual(cache.totalBytesForTesting(), 1800)

        // `a` is still the oldest: losing its full bitmap must not have refreshed it.
        cache.insert(makeImage(bytes: 600, full: false), for: URL(fileURLWithPath: "/d"))
        XCTAssertNil(cache.bestImage(for: a, preferFull: false))
        XCTAssertNotNil(cache.bestImage(for: b, preferFull: false))
    }

    private func makeImage(bytes: Int, full: Bool) -> DecodedImage {
        let width = 10
        let height = max(1, bytes / (width * 4))
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        let cg = ctx.makeImage()!
        return DecodedImage(
            cgImage: cg,
            pixelWidth: width,
            pixelHeight: height,
            sourcePixelWidth: width,
            sourcePixelHeight: height,
            isFullResolution: full
        )
    }
}