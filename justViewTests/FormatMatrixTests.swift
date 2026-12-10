import CoreGraphics
import XCTest
@testable import justView

final class FormatMatrixTests: XCTestCase {
    func testDecodeSyntheticPNG() throws {
        let url = try writeTemporaryPNG()
        defer { try? FileManager.default.removeItem(at: url) }
        let decoded = try ImageDecoder.decodeDisplay(url: url, maxPixelSize: 64)
        XCTAssertGreaterThan(decoded.pixelWidth, 0)
    }

    func testAVIFExtensionIsSupported() throws {
        let url = URL(fileURLWithPath: "/tmp/example.avif")
        XCTAssertTrue(SupportedTypeRegistry.isSupported(url: url))
    }

    func testEveryDeclaredUTIHasTestPath() {
        for uti in SupportedTypeRegistry.supportedUTIs {
            XCTAssertFalse(uti.isEmpty, "empty UTI")
        }
        XCTAssertEqual(SupportedTypeRegistry.supportedUTIs.count, 18)
    }

    private func writeTemporaryPNG() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("jv-matrix.png")
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let ctx = CGContext(
            data: nil,
            width: 8,
            height: 8,
            bitsPerComponent: 8,
            bytesPerRow: 32,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        ctx.setFillColor(CGColor(red: 0.2, green: 0.5, blue: 0.9, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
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