import XCTest
@testable import justView

final class SupportedTypeRegistryTests: XCTestCase {
    func testRegistryMatchesInfoPlist() {
        let registry = Set(SupportedTypeRegistry.supportedUTIs)
        let plist = SupportedTypeRegistry.utisFromInfoPlist()
        XCTAssertFalse(registry.isEmpty)
        XCTAssertEqual(registry, plist)
    }

    func testJpegSupported() {
        let url = URL(fileURLWithPath: "/tmp/x/photo.JPG")
        XCTAssertTrue(SupportedTypeRegistry.isSupported(url: url))
    }

    func testSanitizedOpenableURLsRejectsUnsupportedExtension() {
        let urls = [URL(fileURLWithPath: "/tmp/readme.txt")]
        XCTAssertTrue(SupportedTypeRegistry.sanitizedOpenableURLs(urls).isEmpty)
    }
}