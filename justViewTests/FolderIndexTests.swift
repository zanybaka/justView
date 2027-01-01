import XCTest
@testable import justView

final class FolderIndexTests: XCTestCase {
    func testManualMovieNavigationWrapsWithoutRestartingTheOnlyVideo() {
        let files = ["a.jpg", "b.mov", "c.gif", "d.m4v", "e.MP4", "f.png"].map { URL(fileURLWithPath: "/tmp/" + $0) }
        let first = FolderIndex(urls: files, currentIndex: 1)
        XCTAssertEqual(first.adjacentVideoIndex(.previous), 4)
        XCTAssertEqual(first.adjacentVideoIndex(.next), 3)
        let last = first.withCurrentIndex(4)
        XCTAssertEqual(last.adjacentVideoIndex(.previous), 3)
        XCTAssertEqual(last.adjacentVideoIndex(.next), 1)
        XCTAssertNil(last.nextVideoIndex)
        let only = FolderIndex(urls: Array(files.prefix(3)), currentIndex: 1)
        XCTAssertNil(only.adjacentVideoIndex(.previous))
        XCTAssertNil(only.adjacentVideoIndex(.next))
        XCTAssertNil(first.filtered(by: .photos, openedVideo: true).adjacentVideoIndex(.next))
    }

    func testRemovalAndWrapRespectFilteredType() throws {
        let files = ["a.jpg", "b.mov", "c.gif", "d.m4v"].map { URL(fileURLWithPath: "/tmp/" + $0) }
        let index = FolderIndex(urls: files, currentIndex: 0)
        let photos = index.filtered(by: .automatic, openedVideo: false)
        let remaining = try XCTUnwrap(photos.removingEntry(at: 0))
        XCTAssertEqual(remaining.currentURL, files[2])
        XCTAssertNil(remaining.removingEntry(at: 0))
        let videos = index.filtered(by: .videos, openedVideo: false)
        XCTAssertTrue(videos.currentIsException)
        let previous = videos.withCurrentIndex(try XCTUnwrap(videos.index(at: -1)))
        XCTAssertEqual(previous.currentURL, files[3])
        XCTAssertEqual(previous.url(offset: 1), files[1])
        XCTAssertFalse(previous.currentIsException)
    }

    func testStrictNameSortOrder() throws {
        let names = ["IMG_10.jpg", "IMG_2.jpg", "B.jpg", "a.jpg"]
        let urls = names.map { URL(fileURLWithPath: "/tmp/f/\($0)") }
        let sorted = urls.sorted { a, b in
            NameSortOrder.strict.compare(a.lastPathComponent, b.lastPathComponent) == .orderedAscending
        }
        XCTAssertEqual(sorted.map(\.lastPathComponent), ["B.jpg", "IMG_10.jpg", "IMG_2.jpg", "a.jpg"])
    }

    func testFinderSortOrder() throws {
        let names = ["IMG_10.jpg", "IMG_2.jpg", "b.jpg", "A.jpg"]
        let urls = names.map { URL(fileURLWithPath: "/tmp/f/\($0)") }
        let sorted = urls.sorted { a, b in
            NameSortOrder.finder.compare(a.lastPathComponent, b.lastPathComponent) == .orderedAscending
        }
        XCTAssertEqual(sorted.map(\.lastPathComponent).first, "A.jpg")
        XCTAssertTrue(sorted.map(\.lastPathComponent).contains("IMG_2.jpg"))
    }

    func testLoopIndex() {
        let urls = (0 ..< 3).map { URL(fileURLWithPath: "/tmp/\($0).jpg") }
        let index = FolderIndex(urls: urls, currentIndex: 2)
        XCTAssertEqual(index.index(at: 1), 0)
        XCTAssertEqual(index.index(at: -1), 1)
    }

    func testRemovingEntryShowsNextFileAtSameCursor() throws {
        let urls = (0 ..< 3).map { URL(fileURLWithPath: "/tmp/\($0).jpg") }
        let index = FolderIndex(urls: urls, currentIndex: 1)
        let next = try XCTUnwrap(index.removingEntry(at: 1))
        XCTAssertEqual(next.urls.count, 2)
        XCTAssertEqual(next.currentIndex, 1)
        XCTAssertEqual(next.currentURL?.lastPathComponent, "2.jpg")
    }

    func testRemovingLastEntryShowsPrevious() throws {
        let urls = (0 ..< 3).map { URL(fileURLWithPath: "/tmp/\($0).jpg") }
        let index = FolderIndex(urls: urls, currentIndex: 2)
        let next = try XCTUnwrap(index.removingEntry(at: 2))
        XCTAssertEqual(next.currentIndex, 1)
        XCTAssertEqual(next.currentURL?.lastPathComponent, "1.jpg")
    }

    func testRemovingOnlyEntryReturnsNil() {
        let url = URL(fileURLWithPath: "/tmp/only.jpg")
        let index = FolderIndex(urls: [url], currentIndex: 0)
        XCTAssertNil(index.removingEntry(at: 0))
    }
}
