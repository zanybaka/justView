import AppKit
import ImageIO
import XCTest
@testable import justView

/// Regressions of viewing, printing and settings behaviour.
@MainActor
final class ViewerRegressionTests: XCTestCase {
    func testNavigationReachesSourceResolution() async throws {
        let dir = try makeFolder(names: ["a", "b", "c", "d"], width: 1500, height: 1000)
        defer { try? FileManager.default.removeItem(at: dir) }
        let (session, prefs) = makeSession()
        session.viewportMaxDisplayPixels = { 300 }

        session.open(url: dir.appendingPathComponent("a.jpg"), preferences: prefs)
        try await waitUntil { session.displayedImage?.isFullResolution == true && session.folderIndex != nil }
        session.notifyDisplayedForPrefetch()

        for name in ["b.jpg", "c.jpg", "d.jpg", "c.jpg"] {
            if name == "c.jpg", session.currentURL?.lastPathComponent == "d.jpg" {
                session.goPrevious()
            } else {
                session.goNext()
            }
            XCTAssertEqual(session.currentURL?.lastPathComponent, name)
            try await waitUntil { session.displayedImage?.pixelWidth == 1500 }
            XCTAssertEqual(session.printableImage()?.pixelWidth, 1500, name)
        }
    }

    func testFolderListingFailureKeepsThePhoto() async throws {
        let dir = try makeFolder(names: ["a"], width: 40, height: 30)
        defer { try? FileManager.default.removeItem(at: dir) }
        let (session, prefs) = makeSession()
        let url = dir.appendingPathComponent("a.jpg")
        session.open(url: url, preferences: prefs)
        try await waitUntil { session.displayedImage != nil && session.folderIndex != nil }

        session.folderListingFailed(for: url)

        XCTAssertNotNil(session.noticeMessage)
        XCTAssertNil(session.errorMessage)
        XCTAssertNotNil(session.displayedImage)
    }

    func testRotatedPhotoReportsDimensionsAsShown() throws {
        let dir = try makeFolder(names: ["r"], width: 400, height: 200, orientation: 6)
        defer { try? FileManager.default.removeItem(at: dir) }
        let decoded = try ImageDecoder.decodeDisplay(url: dir.appendingPathComponent("r.jpg"), maxPixelSize: 100)
        XCTAssertEqual(decoded.sourcePixelWidth, 200)
        XCTAssertEqual(decoded.sourcePixelHeight, 400)
        XCTAssertEqual(decoded.pixelHeight, 100)
    }

    func testPrintedPageIsUpright() throws {
        let out = FileManager.default.temporaryDirectory.appendingPathComponent("jv-print-\(UUID().uuidString).pdf")
        defer { try? FileManager.default.removeItem(at: out) }
        let info = try XCTUnwrap(NSPrintInfo.shared.copy() as? NSPrintInfo)
        info.horizontalPagination = .fit
        info.verticalPagination = .fit
        info.jobDisposition = .save
        info.dictionary()[NSPrintInfo.AttributeKey.jobSavingURL] = out
        let operation = NSPrintOperation(view: ImagePrintView(cgImage: twoTone(1200, 900)), printInfo: info)
        operation.showsPrintPanel = false
        operation.showsProgressPanel = false
        XCTAssertTrue(operation.run())

        let page = try XCTUnwrap(CGPDFDocument(out as CFURL)?.page(at: 1))
        let box = page.getBoxRect(.mediaBox)
        let ctx = context(Int(box.width), Int(box.height))
        ctx.drawPDFPage(page)
        let pixels = try XCTUnwrap(ctx.data).bindMemory(to: UInt8.self, capacity: ctx.height * ctx.bytesPerRow)
        var redRows: [Int] = []
        var blueRows: [Int] = []
        for row in 0 ..< ctx.height {
            let i = row * ctx.bytesPerRow + (ctx.width / 2) * 4
            if pixels[i] > 200, pixels[i + 2] < 80 { redRows.append(row) }
            if pixels[i + 2] > 200, pixels[i] < 80 { blueRows.append(row) }
        }
        // Row 0 is the top of the page, where the red half belongs.
        XCTAssertLessThan(try XCTUnwrap(redRows.max()), try XCTUnwrap(blueRows.min()))
    }

    func testOversizedImagesAreTiled() {
        XCTAssertFalse(ImageTiledLayer.isNeeded(width: 16_384, height: 100))
        XCTAssertTrue(ImageTiledLayer.isNeeded(width: 100, height: 16_385))
    }

    func testConcreteCameraTypesCountAsRAW() {
        XCTAssertTrue(ImageDecoder.isRAW(typeIdentifier: "com.canon.cr2-raw-image"))
        XCTAssertTrue(ImageDecoder.isRAW(typeIdentifier: "com.adobe.raw-image"))
        XCTAssertFalse(ImageDecoder.isRAW(typeIdentifier: "public.jpeg"))
        XCTAssertFalse(ImageDecoder.isPreviewLargeEnough(previewMaxSide: 160, targetMaxSide: 3000, sourceMaxSide: 6000))
        XCTAssertTrue(ImageDecoder.isPreviewLargeEnough(previewMaxSide: 3000, targetMaxSide: 3000, sourceMaxSide: 6000))
    }

    func testGIFFrameDelay() {
        XCTAssertEqual(AnimatedGIFPlayer.delay(unclamped: 0.5, clamped: 0.5), 0.5)
        XCTAssertEqual(AnimatedGIFPlayer.delay(unclamped: nil, clamped: 0.2), 0.2)
        XCTAssertEqual(AnimatedGIFPlayer.delay(unclamped: 0, clamped: 0), 0.1)
    }

    func testDefaultViewerClaimsWhatTheAlertSays() {
        XCTAssertEqual(SupportedTypeRegistry.defaultViewerUTIs, ["public.jpeg", "public.png", "public.heic"])
    }

    func testPlaceholderUpdateKeyDisablesUpdates() {
        XCTAssertFalse(UpdateConfiguration.isValidPublicKey("REPLACE_WITH_EDDSA_PUBLIC_KEY"))
        XCTAssertFalse(UpdateConfiguration.isValidPublicKey(nil))
        XCTAssertTrue(UpdateConfiguration.isValidPublicKey(Data(repeating: 7, count: 32).base64EncodedString()))
    }

    // MARK: - Fixtures

    private func makeSession() -> (SessionController, Preferences) {
        let prefs = Preferences(defaults: UserDefaults(suiteName: UUID().uuidString)!)
        return (SessionController(preferences: prefs), prefs)
    }

    private func waitUntil(_ condition: () -> Bool, line: UInt = #line) async throws {
        for _ in 0 ..< 500 {
            if condition() { return }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTFail("condition not met within 5 s", line: line)
    }

    private func context(_ width: Int, _ height: Int) -> CGContext {
        CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
    }

    /// Red top half, blue bottom half.
    private func twoTone(_ width: Int, _ height: Int) -> CGImage {
        let ctx = context(width, height)
        ctx.setFillColor(CGColor(red: 0, green: 0, blue: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height / 2))
        ctx.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
        ctx.fill(CGRect(x: 0, y: height / 2, width: width, height: height - height / 2))
        return ctx.makeImage()!
    }

    private func makeFolder(names: [String], width: Int, height: Int, orientation: Int = 1) throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("jv-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        for name in names {
            let url = dir.appendingPathComponent("\(name).jpg")
            let dest = try XCTUnwrap(CGImageDestinationCreateWithURL(url as CFURL, "public.jpeg" as CFString, 1, nil))
            let props = [kCGImagePropertyOrientation: orientation] as CFDictionary
            CGImageDestinationAddImage(dest, twoTone(width, height), props)
            XCTAssertTrue(CGImageDestinationFinalize(dest))
        }
        return dir
    }
}
