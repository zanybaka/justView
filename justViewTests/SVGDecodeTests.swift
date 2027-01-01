import AppKit
import XCTest
@testable import justView

@MainActor
final class SVGDecodeTests: XCTestCase {
    private let coloredSVG = """
    <svg xmlns="http://www.w3.org/2000/svg" width="120" height="80">
      <rect width="120" height="80" fill="#2244aa"/>
      <rect width="120" height="20" fill="#ffcc00"/>
    </svg>
    """

    func testSVGExtensionIsSupported() {
        XCTAssertTrue(SupportedTypeRegistry.isSupported(url: URL(fileURLWithPath: "/tmp/icon.svg")))
        XCTAssertTrue(SupportedTypeRegistry.isSupported(url: URL(fileURLWithPath: "/tmp/icon.SVGZ")))
        XCTAssertTrue(SupportedTypeRegistry.supportedUTIs.contains("public.svg-image"))
    }

    func testDisplayDecodeKeepsSourceSizeAndOrientation() throws {
        let url = try write(coloredSVG, ext: "svg")
        defer { try? FileManager.default.removeItem(at: url) }
        ImageDecoder.resetImageSourceOpenCountForTesting()
        let decoded = try ImageDecoder.decodeDisplay(url: url, maxPixelSize: 30)
        XCTAssertEqual(ImageDecoder.imageSourceOpenCountForTesting, 0)
        XCTAssertEqual(decoded.sourcePixelWidth, 120)
        XCTAssertEqual(decoded.sourcePixelHeight, 80)
        // Zoom and printing must still have the vector source after a small first display.
        XCTAssertTrue(decoded.isFullResolution)
        XCTAssertTrue(decoded.isDisplayAlreadyAtSourceResolution)
        let preview = try render(decoded, width: 30, height: 20)
        let top = rgb(preview, x: 2, y: 1)
        let bottom = rgb(preview, x: 2, y: 16)
        XCTAssertGreaterThan(top.r, 240)
        XCTAssertGreaterThan(top.g, 180)
        XCTAssertLessThan(top.b, 20)
        XCTAssertLessThan(bottom.r, 60)
        XCTAssertLessThan(bottom.g, 100)
        XCTAssertGreaterThan(bottom.b, 140)
    }

    func testFullDecodeMatchesDeclaredSize() throws {
        let url = try write(coloredSVG, ext: "svg")
        defer { try? FileManager.default.removeItem(at: url) }
        let decoded = try ImageDecoder.decodeFull(url: url)
        XCTAssertEqual(decoded.pixelWidth, 120)
        XCTAssertEqual(decoded.pixelHeight, 80)
        XCTAssertTrue(decoded.isFullResolution)
        XCTAssertTrue(decoded.isDisplayAlreadyAtSourceResolution)
        let meta = try ImageDecoder.metadata(url: url)
        XCTAssertEqual(meta.pixelWidth, 120)
        XCTAssertEqual(meta.pixelHeight, 80)
    }

    func testViewBoxOnlyUsesViewBoxAsSourceSize() throws {
        let svg = """
        <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 200 100">
          <rect width="200" height="100" fill="#00aa00"/>
        </svg>
        """
        let url = try write(svg, ext: "svg")
        defer { try? FileManager.default.removeItem(at: url) }
        let decoded = try ImageDecoder.decodeFull(url: url)
        XCTAssertEqual(decoded.sourcePixelWidth, 200)
        XCTAssertEqual(decoded.sourcePixelHeight, 100)
        let pixel = rgb(try render(decoded, width: 200, height: 100), x: 10, y: 10)
        XCTAssertLessThan(pixel.r, 40)
        XCTAssertGreaterThan(pixel.g, 140)
        XCTAssertLessThan(pixel.b, 40)
    }

    func testNonSVGThrowsCannotDecode() throws {
        let url = try write("not an image", ext: "svg")
        defer { try? FileManager.default.removeItem(at: url) }
        XCTAssertThrowsError(try ImageDecoder.decodeFull(url: url)) { error in
            XCTAssertEqual(error as? ImageDecoderError, .cannotDecode)
        }
    }

    func testHugeDeclaredSizeThrowsBeforeDrawing() throws {
        let svg = """
        <svg xmlns="http://www.w3.org/2000/svg"
             width="100000"
             height="100000"></svg>
        """
        let url = try write(svg, ext: "svg")
        defer { try? FileManager.default.removeItem(at: url) }
        let start = ContinuousClock.now
        XCTAssertThrowsError(try ImageDecoder.decodeFull(url: url)) { error in
            XCTAssertEqual(error as? ImageDecoderError, .tooLarge)
        }
        XCTAssertLessThan(start.duration(to: .now), .seconds(2))
    }

    func testSVGZDecodesLikeSVG() throws {
        let gz = Data(base64Encoded: """
        H4sIAAAAAAAC/33OTQ6CQAxA4T2naOqelsqCmBnuQkbmJxnUQEM5vrJypfv3Jc9te4JjqY/NY1Z93YjM\
        rLVr+1wTCTPTp0CwctfssRNGyHNJWT0OjGMD4NY56K8AYqnV40Wk76cJ6T+QL4gxBOYTuPNgbN6pe/jt\
        qgAAAA==
        """)!
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("jv-svgz-\(UUID().uuidString).svgz")
        try gz.write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let decoded = try ImageDecoder.decodeFull(url: url)
        XCTAssertEqual(decoded.sourcePixelWidth, 120)
        XCTAssertEqual(decoded.sourcePixelHeight, 80)
        let preview = try render(decoded, width: 120, height: 80)
        let top = rgb(preview, x: 4, y: 4)
        let bottom = rgb(preview, x: 4, y: 70)
        XCTAssertGreaterThan(top.r, 240)
        XCTAssertGreaterThan(top.g, 180)
        XCTAssertLessThan(top.b, 20)
        XCTAssertLessThan(bottom.r, 60)
        XCTAssertGreaterThan(bottom.b, 140)
    }

    func testInputLimitAppliesBeforeParsingOrInflating() throws {
        for ext in ["svg", "svgz"] {
            let url = try write("", ext: ext)
            defer { try? FileManager.default.removeItem(at: url) }
            let file = try FileHandle(forWritingTo: url)
            try file.truncate(atOffset: 32 * 1024 * 1024 + 1)
            try file.close()
            XCTAssertThrowsError(try ImageDecoder.metadata(url: url)) { error in
                XCTAssertEqual(error as? ImageDecoderError, .tooLarge)
            }
        }
    }

    func testInvalidSVGZIsRejected() throws {
        let url = try write(coloredSVG, ext: "SVGZ")
        defer { try? FileManager.default.removeItem(at: url) }
        XCTAssertThrowsError(try ImageDecoder.decodeFull(url: url)) { error in
            XCTAssertEqual(error as? ImageDecoderError, .cannotDecode)
        }
    }

    func testOversizedViewBoxIsRejectedEvenForTinyPreview() throws {
        let svg = """
        <svg xmlns="http://www.w3.org/2000/svg" viewBox="-20 0 32769 10"></svg>
        """
        let url = try write(svg, ext: "svg")
        defer { try? FileManager.default.removeItem(at: url) }
        XCTAssertThrowsError(try ImageDecoder.decodeDisplay(url: url, maxPixelSize: 64)) { error in
            XCTAssertEqual(error as? ImageDecoderError, .tooLarge)
        }
    }

    func testGzipInflateStopsAtCap() throws {
        let gz = Data(base64Encoded: "H4sIAAAAAAAC/2NgGB4AAHaoccnIAAAA")!
        XCTAssertThrowsError(try SVGImage.inflateGzip(gz, maxBytes: 50)) { error in
            XCTAssertEqual(error as? ImageDecoderError, .tooLarge)
        }
    }

    func testInfoPanelUsesSVGSourceSize() throws {
        let url = try write(coloredSVG, ext: "svg")
        defer { try? FileManager.default.removeItem(at: url) }
        let snap = ImageInfoLoader.load(url: url)
        XCTAssertEqual(snap.dimensionLine, "120 × 80")
    }

    private func write(_ text: String, ext: String) throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("jv-svg-\(UUID().uuidString).\(ext)")
        try text.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    private func render(_ decoded: DecodedImage, width: Int, height: Int) throws -> CGImage {
        guard case .svg(let svg) = decoded.content else {
            XCTFail("Expected a vector source")
            throw ImageDecoderError.cannotDecode
        }
        let context = try XCTUnwrap(CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        svg.draw(in: CGRect(x: 0, y: 0, width: width, height: height))
        return try XCTUnwrap(context.makeImage())
    }

    private func rgb(_ image: CGImage, x: Int, y: Int) -> (r: UInt8, g: UInt8, b: UInt8) {
        guard let data = image.dataProvider?.data, let ptr = CFDataGetBytePtr(data) else {
            return (0, 0, 0)
        }
        let i = y * image.bytesPerRow + x * 4
        return (ptr[i], ptr[i + 1], ptr[i + 2])
    }
}
