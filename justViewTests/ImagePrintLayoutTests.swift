import CoreGraphics
import XCTest
@testable import justView

final class ImagePrintLayoutTests: XCTestCase {
    func testAspectFitCentersWideImage() {
        let container = CGRect(x: 0, y: 0, width: 200, height: 100)
        let rect = ImagePrintLayout.aspectFitRect(imageSize: NSSize(width: 400, height: 100), in: container)
        XCTAssertEqual(rect.width, 200, accuracy: 0.01)
        XCTAssertEqual(rect.height, 50, accuracy: 0.01)
        XCTAssertEqual(rect.midX, 100, accuracy: 0.01)
        XCTAssertEqual(rect.midY, 50, accuracy: 0.01)
    }

    func testAspectFitCentersTallImage() {
        let container = CGRect(x: 10, y: 20, width: 100, height: 200)
        let rect = ImagePrintLayout.aspectFitRect(imageSize: NSSize(width: 50, height: 200), in: container)
        XCTAssertEqual(rect.width, 50, accuracy: 0.01)
        XCTAssertEqual(rect.height, 200, accuracy: 0.01)
        XCTAssertEqual(rect.midX, 60, accuracy: 0.01)
        XCTAssertEqual(rect.midY, 120, accuracy: 0.01)
    }
}