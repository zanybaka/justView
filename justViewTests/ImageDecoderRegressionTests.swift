import CoreGraphics
import ImageIO
import XCTest
@testable import justView

/// Guards against perf regressions on the ImageIO decode hot path.
final class ImageDecoderRegressionTests: XCTestCase {
    func testDecodeDisplayOpensImageSourceOnce() throws {
        let url = try writeSyntheticPNG(width: 64, height: 64)
        defer { try? FileManager.default.removeItem(at: url) }
        ImageDecoder.resetImageSourceOpenCountForTesting()
        _ = try ImageDecoder.decodeDisplay(url: url, maxPixelSize: 32)
        XCTAssertEqual(ImageDecoder.imageSourceOpenCountForTesting, 1)
    }

    func testDecodeFullOpensImageSourceOnce() throws {
        let url = try writeSyntheticPNG(width: 128, height: 96)
        defer { try? FileManager.default.removeItem(at: url) }
        ImageDecoder.resetImageSourceOpenCountForTesting()
        let decoded = try ImageDecoder.decodeFull(url: url)
        XCTAssertEqual(ImageDecoder.imageSourceOpenCountForTesting, 1)
        XCTAssertEqual(decoded.sourcePixelWidth, 128)
        XCTAssertEqual(decoded.sourcePixelHeight, 96)
    }

    func testDisplayDecodeEmbedsSourceDimensions() throws {
        let url = try writeSyntheticPNG(width: 100, height: 50)
        defer { try? FileManager.default.removeItem(at: url) }
        let decoded = try ImageDecoder.decodeDisplay(url: url, maxPixelSize: 40)
        XCTAssertEqual(decoded.sourcePixelWidth, 100)
        XCTAssertEqual(decoded.sourcePixelHeight, 50)
        XCTAssertFalse(decoded.isDisplayAlreadyAtSourceResolution)
    }

    func testSkipsFullUpgradeWhenDisplayMatchesSource() throws {
        let url = try writeSyntheticPNG(width: 16, height: 16)
        defer { try? FileManager.default.removeItem(at: url) }
        let decoded = try ImageDecoder.decodeDisplay(url: url, maxPixelSize: 4096)
        XCTAssertTrue(decoded.isDisplayAlreadyAtSourceResolution)
    }

    func testDecodeDisplayCompletesWithinBudget() throws {
        let url = try writeSyntheticPNG(width: 512, height: 512)
        defer { try? FileManager.default.removeItem(at: url) }
        let start = ContinuousClock.now
        for _ in 0 ..< 5 {
            _ = try ImageDecoder.decodeDisplay(url: url, maxPixelSize: 2048)
            ImageDecoder.resetImageSourceOpenCountForTesting()
        }
        let elapsed = start.duration(to: ContinuousClock.now)
        XCTAssertLessThan(elapsed, .seconds(2), "display decode loop should stay fast on 512² PNG")
    }

    func testDecodeDisplayPerformanceSmoke() throws {
        let url = try writeSyntheticPNG(width: 256, height: 256)
        defer { try? FileManager.default.removeItem(at: url) }
        measure {
            for _ in 0 ..< 3 {
                ImageDecoder.resetImageSourceOpenCountForTesting()
                _ = try? ImageDecoder.decodeDisplay(url: url, maxPixelSize: 1024)
            }
        }
    }

    private func writeSyntheticPNG(width: Int, height: Int) throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("jv-perf-\(UUID().uuidString).png")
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
        ctx.setFillColor(CGColor(gray: 0.5, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        guard let image = ctx.makeImage() else {
            throw NSError(domain: "test", code: 1)
        }
        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil) else {
            throw NSError(domain: "test", code: 2)
        }
        CGImageDestinationAddImage(dest, image, nil)
        XCTAssertTrue(CGImageDestinationFinalize(dest))
        return url
    }
}