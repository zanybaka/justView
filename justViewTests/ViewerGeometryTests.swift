import XCTest
@testable import justView

final class ViewerGeometryTests: XCTestCase {
    func testSmallImageStaysAt100Percent() {
        let result = ViewerGeometry.initialScale(
            imageSizePoints: CGSize(width: 100, height: 80),
            viewportSizePoints: CGSize(width: 800, height: 600)
        )
        XCTAssertTrue(result.isSmall)
        XCTAssertEqual(result.scale, 1, accuracy: 0.001)
    }

    func testZoomPanAdjustmentKeepsAnchor() {
        let img = CGSize(width: 400, height: 300)
        let mid = CGPoint(x: 500, y: 400)
        let anchor = CGPoint(x: 550, y: 420)
        let pan = ViewerGeometry.panOffset(
            afterZoomFrom: 1,
            to: 2,
            imageSizePoints: img,
            boundsMid: mid,
            currentPan: .zero,
            anchor: anchor
        )
        XCTAssertEqual(mid.x + pan.x, 450, accuracy: 0.01)
    }

    func testLargeImageFits() {
        let result = ViewerGeometry.initialScale(
            imageSizePoints: CGSize(width: 1600, height: 900),
            viewportSizePoints: CGSize(width: 800, height: 600)
        )
        XCTAssertFalse(result.isSmall)
        XCTAssertEqual(result.scale, 0.5, accuracy: 0.001)
    }
}