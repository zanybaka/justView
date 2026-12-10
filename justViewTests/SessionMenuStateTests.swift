import XCTest
@testable import justView

@MainActor
final class SessionMenuStateTests: XCTestCase {
    private func makeSession() -> (SessionController, Preferences) {
        let prefs = Preferences(defaults: UserDefaults(suiteName: UUID().uuidString)!)
        return (SessionController(preferences: prefs), prefs)
    }

    func testCanShowInfoPanelRequiresURLAndNoError() {
        let (session, prefs) = makeSession()
        XCTAssertFalse(session.canShowInfoPanel())

        let url = URL(fileURLWithPath: "/tmp/a.jpg")
        session.open(url: url, preferences: prefs)
        XCTAssertTrue(session.canShowInfoPanel())

        session.reportDecodeError("bad", for: url)
        XCTAssertFalse(session.canShowInfoPanel())
    }

    func testCanMoveCurrentToTrashMatchesInfoGating() {
        let (session, prefs) = makeSession()
        XCTAssertFalse(session.canMoveCurrentToTrash())

        let url = URL(fileURLWithPath: "/tmp/a.jpg")
        session.open(url: url, preferences: prefs)
        XCTAssertTrue(session.canMoveCurrentToTrash())

        session.reportDecodeError("bad", for: url)
        XCTAssertFalse(session.canMoveCurrentToTrash())
    }

    func testPrintableImageNilWhenNoFileOrError() {
        let (session, prefs) = makeSession()
        XCTAssertNil(session.printableImage())

        let url = URL(fileURLWithPath: "/tmp/a.jpg")
        session.open(url: url, preferences: prefs)
        XCTAssertNil(session.printableImage())

        session.reportDecodeError("bad", for: url)
        XCTAssertNil(session.printableImage())
    }
}