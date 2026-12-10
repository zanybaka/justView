import CoreGraphics
import XCTest
@testable import justView

final class ImageInfoLoaderTests: XCTestCase {
    func testLoadSyntheticPNG() throws {
        let url = try writePNG(width: 120, height: 80)
        defer { try? FileManager.default.removeItem(at: url) }
        let snap = ImageInfoLoader.load(url: url)
        XCTAssertEqual(snap.fileName, url.lastPathComponent)
        XCTAssertEqual(snap.dimensionLine, "120 × 80")
        XCTAssertNotNil(snap.byteSize)
    }

    func testFormatByteCount() {
        XCTAssertTrue(ImageInfoLoader.formatByteCount(1024).contains("KB")
            || ImageInfoLoader.formatByteCount(1024).contains("kB"))
    }

    private func writePNG(width: Int, height: Int) throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("jv-info-\(UUID().uuidString).png")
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
        ctx.setFillColor(CGColor(gray: 0.4, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        guard let image = ctx.makeImage(),
              let dest = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil)
        else {
            throw NSError(domain: "test", code: 1)
        }
        CGImageDestinationAddImage(dest, image, nil)
        XCTAssertTrue(CGImageDestinationFinalize(dest))
        return url
    }
}