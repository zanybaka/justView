import AppKit
import AVFoundation
import AVKit
import XCTest
@testable import justView

@MainActor
final class VideoTests: XCTestCase {
    private func folder() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
        addTeardownBlock { try FileManager.default.removeItem(at: url) }
        return url
    }

    private func waitUntil(_ condition: () -> Bool, file: StaticString = #filePath, line: UInt = #line) async throws {
        for _ in 0..<250 {
            if condition() { return }
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTFail("Timed out", file: file, line: line)
    }

    private func key(_ code: UInt16, flags: NSEvent.ModifierFlags = []) -> NSEvent {
        NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0,
                         windowNumber: 0, context: nil, characters: "", charactersIgnoringModifiers: "",
                         isARepeat: false, keyCode: code)!
    }

    private func isolatedPreferences() throws -> Preferences {
        let suite = "justViewTests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }
        return Preferences(defaults: defaults)
    }

    func testModeMenuSettingsAndPersistence() async throws {
        let suite = "justViewTests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let prefs = Preferences(defaults: defaults)
        XCTAssertEqual(prefs.videoEndMode, .stop)
        defaults.set("unknown", forKey: "videoEndMode")
        XCTAssertEqual(prefs.videoEndMode, .stop)
        let settings = SettingsFormView(preferences: prefs)
        let delegate = AppDelegate(preferences: prefs)
        let browsing = delegate.makeBrowsingMenu()
        XCTAssertEqual(browsing.items.map(\.title), ["Automatic", "Photos Only", "Videos Only", "Photos and Videos"])
        XCTAssertEqual(prefs.folderBrowsingMode, .automatic)
        defaults.set("unknown", forKey: "folderBrowsingMode")
        XCTAssertEqual(prefs.folderBrowsingMode, .automatic)
        func findModePopup(_ view: NSView, titles: [String]) -> NSPopUpButton? {
            if let popup = view as? NSPopUpButton, popup.itemTitles == titles {
                return popup
            }
            return view.subviews.lazy.compactMap { findModePopup($0, titles: titles) }.first
        }
        let popup = try XCTUnwrap(findModePopup(settings, titles: VideoEndMode.allCases.map(\.title)))
        let filter = try XCTUnwrap(findModePopup(settings, titles: browsing.items.map(\.title)))
        for (index, mode) in FolderBrowsingMode.allCases.enumerated() {
            browsing.performActionForItem(at: index)
            XCTAssertEqual(filter.titleOfSelectedItem, mode.title)
            XCTAssertEqual(Preferences(defaults: try XCTUnwrap(UserDefaults(suiteName: suite))).folderBrowsingMode, mode)
            for item in browsing.items { XCTAssertTrue(delegate.validateMenuItem(item)) }
            XCTAssertEqual(browsing.items.filter { $0.state == .on }.map(\.title), [mode.title])
        }
        filter.selectItem(at: 0)
        XCTAssertTrue(filter.sendAction(filter.action, to: filter.target))
        XCTAssertEqual(prefs.folderBrowsingMode, .automatic)
        let panel = NSWindow(contentRect: NSRect(x: 0, y: 0, width: UtilityWindowMetrics.defaultWidth, height: 600),
                             styleMask: .titled, backing: .buffered, defer: false)
        panel.contentView = settings
        panel.orderFront(nil)
        defer { panel.orderOut(nil) }
        settings.layoutSubtreeIfNeeded()
        XCTAssertFalse(popup.visibleRect.isEmpty)
        XCTAssertFalse(filter.visibleRect.isEmpty)
        if let destination = ProcessInfo.processInfo.environment["JV_PREVIEW"] {
            let rep = try XCTUnwrap(settings.bitmapImageRepForCachingDisplay(in: settings.bounds))
            settings.cacheDisplay(in: settings.bounds, to: rep)
            let file = URL(fileURLWithPath: destination).appendingPathComponent("settings.png")
            try rep.representation(using: .png, properties: [:])?.write(to: file)
        }
        let file = try folder().appendingPathComponent("clip.mp4")
        try await VideoFixture.write(to: file)
        let frame = NSRect(x: 0, y: 0, width: 640, height: 360)
        let window = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
        let video = VideoView(url: file, frame: frame, preferences: prefs)
        window.contentView?.addSubview(video)
        window.orderFront(nil)
        defer { video.stop(); window.orderOut(nil) }
        video.start()
        try await waitUntil { video.controls != nil }
        video.player.pause()
        let bar = try XCTUnwrap(video.controls)
        let button = try XCTUnwrap(bar.subviews.compactMap { $0 as? NSButton }.first { $0.toolTip?.contains("Stop at End") == true })
        for (index, mode) in VideoEndMode.allCases.enumerated() {
            let menu = video.endModeMenu()
            XCTAssertEqual(menu.items.map(\.title), ["Stop at End", "Repeat Video", "Play Next Video"])
            XCTAssertNotNil(menu.items[index].image)
            menu.performActionForItem(at: index)
            XCTAssertEqual(popup.titleOfSelectedItem, mode.title)
            XCTAssertEqual(Preferences(defaults: try XCTUnwrap(UserDefaults(suiteName: suite))).videoEndMode, mode)
            XCTAssertEqual(video.endModeMenu().items.filter { $0.state == .on }.map(\.title), [mode.title])
            XCTAssertTrue(button.toolTip?.contains(mode.title) == true)
            XCTAssertNotNil(button.image)
            XCTAssertEqual(video.player.rate, 0)
            if let destination = ProcessInfo.processInfo.environment["JV_PREVIEW"] {
                window.contentView?.layoutSubtreeIfNeeded()
                let rep = try XCTUnwrap(button.bitmapImageRepForCachingDisplay(in: button.bounds))
                button.cacheDisplay(in: button.bounds, to: rep)
                let file = URL(fileURLWithPath: destination).appendingPathComponent(mode.rawValue + ".png")
                try rep.representation(using: .png, properties: [:])?.write(to: file)
            }
        }
        popup.selectItem(at: 1)
        XCTAssertTrue(popup.sendAction(popup.action, to: popup.target))
        XCTAssertEqual(prefs.videoEndMode, .repeatOne)
        XCTAssertTrue(button.toolTip?.contains("Repeat Video") == true)
        let duration = try XCTUnwrap(video.player.currentItem?.duration)
        await video.player.seek(to: duration, toleranceBefore: .zero, toleranceAfter: .zero)
        try await Task.sleep(for: .milliseconds(150))
        XCTAssertEqual(video.player.rate, 0, "Seeking to the end while paused should not start a repeat")
        XCTAssertTrue(video.handleKey(key(48, flags: .shift)))
        XCTAssertTrue(video.handleKey(key(123)))
        XCTAssertEqual(bar.focused, .endMode)
        bar.setHover(.endMode)
        XCTAssertTrue(bar.holdsControls)
    }

    func testNaturalEndStopRepeatAndAdvancePastPhotos() async throws {
        let prefs = try isolatedPreferences()
        prefs.folderBrowsingMode = .all
        let dir = try folder()
        let first = dir.appendingPathComponent("01.mp4")
        let photo = dir.appendingPathComponent("02.jpg")
        let last = dir.appendingPathComponent("03.mov")
        try await VideoFixture.write(to: first, frames: 10)
        try Data().write(to: photo)
        try await VideoFixture.write(to: last, frames: 10, type: .mov)
        try Data().write(to: dir.appendingPathComponent("04.png"))
        let session = SessionController(preferences: prefs)
        let viewer = ViewerView(session: session)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 640, height: 360),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = viewer
        window.orderFront(nil)
        defer { viewer.stopVideo(); window.orderOut(nil) }
        session.open(url: first, preferences: prefs)
        let video = try XCTUnwrap(viewer.videoView)
        let player = video.player
        try await waitUntil { video.controls != nil && player.rate > 0 }
        try await waitUntil { player.rate == 0 && player.currentTime().seconds >= 0.99 }
        XCTAssertEqual(session.currentURL, first)
        XCTAssertEqual(session.folderIndex?.nextVideoIndex, 2)
        prefs.videoEndMode = .repeatOne
        XCTAssertEqual(player.rate, 0)
        player.isMuted = true
        player.volume = 0.5
        player.defaultRate = 1.25
        viewer.keyDown(with: key(49))
        try await waitUntil { player.currentTime().seconds < 0.5 }
        try await waitUntil { player.currentTime().seconds > 0.7 }
        try await waitUntil { player.currentTime().seconds < 0.5 && player.rate == 1.25 }
        XCTAssertTrue(viewer.videoView === video)
        XCTAssertTrue(player.isMuted)
        let oldItem = try XCTUnwrap(player.currentItem)
        prefs.videoEndMode = .next
        try await waitUntil { session.currentURL == last && viewer.videoView?.controls != nil }
        XCTAssertNil(player.currentItem)
        XCTAssertNil(video.onPlayNext)
        XCTAssertNil(session.folderIndex?.nextVideoIndex)
        let lastVideo = try XCTUnwrap(viewer.videoView)
        XCTAssertEqual(lastVideo.player.rate, 1.25)
        XCTAssertEqual(lastVideo.player.volume, 0.5)
        XCTAssertTrue(lastVideo.player.isMuted)
        NotificationCenter.default.post(name: AVPlayerItem.didPlayToEndTimeNotification, object: oldItem)
        try await waitUntil { lastVideo.player.rate == 0 && lastVideo.player.currentTime().seconds >= 0.99 }
        XCTAssertTrue(viewer.videoView === lastVideo)
        XCTAssertEqual(session.currentURL, last)
        session.goPrevious()
        XCTAssertEqual(session.currentURL, photo)
    }

    func testManualMovieButtonsAndShortcutsInMixedFolder() async throws {
        let dir = try folder()
        let a = dir.appendingPathComponent("a.mp4")
        let b = dir.appendingPathComponent("b.png")
        let c = dir.appendingPathComponent("c.mov")
        let d = dir.appendingPathComponent("d.mp4")
        try await VideoFixture.write(to: a)
        try Data().write(to: b)
        try await VideoFixture.write(to: c, type: .mov)
        try FileManager.default.copyItem(at: a, to: d)
        let prefs = try isolatedPreferences()
        prefs.folderBrowsingMode = .all
        prefs.videoEndMode = .repeatOne
        let session = SessionController(preferences: prefs)
        let controller = MainWindowController(session: session, preferences: prefs, initialFiles: [a])
        let window = try XCTUnwrap(controller.window)
        let viewer = try XCTUnwrap(window.contentView as? ViewerView)
        controller.showWindow(nil)
        defer { viewer.stopVideo(); controller.close() }
        func transport() throws -> [NSButton] {
            let bar = try XCTUnwrap(viewer.videoView?.controls)
            let stack = try XCTUnwrap(bar.subviews.compactMap { $0 as? NSStackView }.first { $0.arrangedSubviews.count == 5 })
            return stack.arrangedSubviews.compactMap { $0 as? NSButton }
        }
        try await waitUntil { viewer.videoView?.controls != nil && session.folderIndex != nil }
        let initial = try XCTUnwrap(viewer.videoView)
        let next = try XCTUnwrap(transport().last)
        XCTAssertEqual(initial.player.defaultRate, 1)
        initial.player.pause()
        initial.player.isMuted = true
        let speed = NSMenuItem()
        speed.representedObject = Float(1.5)
        initial.chooseSpeed(speed)
        XCTAssertEqual(initial.player.rate, 0)
        prefs.folderBrowsingMode = .photos
        XCTAssertFalse(next.isEnabled)
        window.sendEvent(key(124, flags: [.option, .command]))
        XCTAssertTrue(viewer.videoView === initial)
        prefs.folderBrowsingMode = .all
        XCTAssertTrue(next.isEnabled)
        next.performClick(nil)
        XCTAssertEqual(session.currentURL, c)
        XCTAssertNil(initial.player.currentItem)
        try await waitUntil { viewer.videoView?.controls != nil }
        XCTAssertEqual(viewer.videoView?.player.timeControlStatus, .paused)
        XCTAssertEqual(viewer.videoView?.player.currentTime().seconds, 0)
        let buttons = try XCTUnwrap(viewer.videoView?.controls).subviews.compactMap { $0 as? NSButton }
        XCTAssertTrue(buttons.contains { $0.title == "1.5×" })
        XCTAssertEqual(viewer.videoView?.player.isMuted, true)
        window.sendEvent(key(48))
        window.sendEvent(key(123))
        window.sendEvent(key(123))
        XCTAssertEqual(viewer.videoView?.controls?.focused, .previousVideo)
        window.sendEvent(key(36))
        XCTAssertEqual(session.currentURL, a)
        XCTAssertEqual(viewer.videoView?.player.defaultRate, 1.5)
        XCTAssertEqual(viewer.videoView?.player.timeControlStatus, .paused)
        window.sendEvent(key(123, flags: [.option, .command]))
        XCTAssertEqual(session.currentURL, d)
        window.sendEvent(key(124, flags: [.option, .command]))
        XCTAssertEqual(session.currentURL, a)
        try await waitUntil { viewer.videoView?.controls != nil }
        XCTAssertEqual(viewer.videoView?.player.timeControlStatus, .paused)
        window.sendEvent(key(49))
        try await waitUntil { viewer.videoView?.player.rate == 1.5 }
        window.sendEvent(key(48))
        window.sendEvent(key(124))
        window.sendEvent(key(124))
        XCTAssertEqual(viewer.videoView?.controls?.focused, .nextVideo)
        window.sendEvent(key(49))
        XCTAssertEqual(session.currentURL, c)
        try await waitUntil { viewer.videoView?.player.rate == 1.5 }
        window.sendEvent(key(123, flags: .command))
        XCTAssertEqual(session.currentURL, b)
        XCTAssertEqual(prefs.videoEndMode, .repeatOne)
        session.goNext()
        XCTAssertEqual(viewer.videoView?.player.defaultRate, 1.5)
        viewer.stopVideo()

        let freshSession = SessionController(preferences: prefs)
        let freshViewer = ViewerView(session: freshSession)
        defer { freshViewer.stopVideo() }
        freshSession.open(url: a, preferences: prefs)
        XCTAssertEqual(freshViewer.videoView?.player.defaultRate, 1.5)
    }

    func testManualFileNavigationKeepsPauseButExplicitOpenPlays() async throws {
        let dir = try folder()
        let first = dir.appendingPathComponent("a.mp4")
        let last = dir.appendingPathComponent("b.mov")
        try await VideoFixture.write(to: first)
        try await VideoFixture.write(to: last, type: .mov)
        let prefs = try isolatedPreferences()
        prefs.videoEndMode = .next
        let session = SessionController(preferences: prefs)
        let controller = MainWindowController(session: session, preferences: prefs, initialFiles: [first])
        let window = try XCTUnwrap(controller.window)
        let viewer = try XCTUnwrap(window.contentView as? ViewerView)
        controller.showWindow(nil)
        defer { viewer.stopVideo(); controller.close() }
        try await waitUntil { viewer.videoView?.controls != nil && session.folderIndex != nil }
        window.sendEvent(key(49))
        let initial = try XCTUnwrap(viewer.videoView)
        XCTAssertEqual(initial.player.timeControlStatus, .paused)
        initial.player.volume = 0.5
        await initial.player.seek(to: CMTime(seconds: 2, preferredTimescale: 600))
        for (code, url) in [(UInt16(124), last), (UInt16(123), first)] {
            window.sendEvent(key(code, flags: .command))
            XCTAssertEqual(session.currentURL, url)
            let video = try XCTUnwrap(viewer.videoView)
            XCTAssertEqual(video.player.timeControlStatus, .paused)
            try await waitUntil { video.controls != nil }
            try await Task.sleep(for: .milliseconds(150))
            XCTAssertEqual(video.player.currentTime().seconds, 0)
            XCTAssertEqual(video.player.rate, 0)
            XCTAssertEqual(video.player.volume, 0.5)
            XCTAssertFalse(video.player.isMuted)
            XCTAssertFalse(video.timelineRunning)
        }
        session.open(url: last, preferences: prefs)
        try await waitUntil { viewer.videoView?.player.timeControlStatus == .playing }
    }

    func testPauseSurvivesBrowsingPhotosUntilPlaybackResumes() async throws {
        let dir = try folder()
        let first = dir.appendingPathComponent("a.mp4")
        let last = dir.appendingPathComponent("d.mov")
        try await VideoFixture.write(to: first)
        try await VideoFixture.write(to: last, type: .mov)
        try writePhoto(to: dir.appendingPathComponent("b.png"))
        try writePhoto(to: dir.appendingPathComponent("c.png"))
        let prefs = try isolatedPreferences()
        prefs.folderBrowsingMode = .all
        prefs.videoEndMode = .next
        let session = SessionController(preferences: prefs)
        let controller = MainWindowController(session: session, preferences: prefs, initialFiles: [first])
        let window = try XCTUnwrap(controller.window)
        let viewer = try XCTUnwrap(window.contentView as? ViewerView)
        controller.showWindow(nil)
        defer { viewer.stopVideo(); controller.close() }
        try await waitUntil { viewer.videoView?.controls != nil && session.folderIndex != nil }
        window.sendEvent(key(49))
        let initial = try XCTUnwrap(viewer.videoView)
        initial.player.defaultRate = 1.5
        initial.player.volume = 0.5
        initial.player.isMuted = true

        func browse(_ arrow: UInt16, to destination: URL) async throws -> VideoView {
            window.sendEvent(key(arrow, flags: .command))
            for _ in 0..<2 {
                XCTAssertNil(viewer.videoView)
                try await waitUntil { session.displayedImage != nil }
                window.sendEvent(key(arrow))
            }
            XCTAssertEqual(session.currentURL, destination)
            let video = try XCTUnwrap(viewer.videoView)
            try await waitUntil { video.controls != nil }
            return video
        }

        for (arrow, destination) in [(UInt16(124), last), (UInt16(123), first)] {
            let video = try await browse(arrow, to: destination)
            XCTAssertEqual(video.player.timeControlStatus, .paused)
            XCTAssertEqual(video.player.currentTime().seconds, 0)
            XCTAssertEqual(video.player.defaultRate, 1.5)
            XCTAssertEqual(video.player.volume, 0.5)
            XCTAssertTrue(video.player.isMuted)
            XCTAssertFalse(video.timelineRunning)
        }
        // Cross both photos and the next movie before any of them can finish loading.
        for arrow in [UInt16(124), UInt16(123)] {
            for _ in 0..<3 { window.sendEvent(key(arrow, flags: .command)) }
        }
        XCTAssertEqual(session.currentURL, first)
        try await waitUntil { viewer.videoView?.controls != nil }
        XCTAssertEqual(viewer.videoView?.player.timeControlStatus, .paused)
        XCTAssertEqual(viewer.videoView?.player.currentTime().seconds, 0)
        window.sendEvent(key(49))
        try await waitUntil { viewer.videoView?.player.rate == 1.5 }
        let playing = try await browse(124, to: last)
        try await waitUntil { playing.player.rate == 1.5 && playing.player.currentTime().seconds > 0 }

        window.sendEvent(key(49))
        window.sendEvent(key(123, flags: .command))
        try await waitUntil { session.displayedImage != nil }
        session.open(url: first, preferences: prefs)
        try await waitUntil { viewer.videoView?.player.timeControlStatus == .playing }
    }

    /// Exercise the running app's real document-open handler, including delivery by macOS.
    func testLaunchServicesOpenWhilePaused() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["JV_OPEN_TEST"] == "1")
        let host = try XCTUnwrap(NSApp.delegate as? AppDelegate)
        let viewer = try XCTUnwrap(NSApp.windows.compactMap { $0.contentView as? ViewerView }.first)
        let window = try XCTUnwrap(viewer.window)
        let defaults = UserDefaults.standard
        let arguments = defaults.volatileDomain(forName: UserDefaults.argumentDomain)
        var overrides = arguments
        overrides["folderBrowsingMode"] = FolderBrowsingMode.all.rawValue
        defaults.setVolatileDomain(overrides, forName: UserDefaults.argumentDomain)
        defer {
            viewer.stopVideo()
            defaults.setVolatileDomain(arguments, forName: UserDefaults.argumentDomain)
        }
        let dir = try folder()
        let first = dir.appendingPathComponent("a.mp4")
        let photo = dir.appendingPathComponent("b.png")
        let second = dir.appendingPathComponent("c.mov")
        let third = dir.appendingPathComponent("d.m4v")
        try await VideoFixture.write(to: first)
        try writePhoto(to: photo)
        try await VideoFixture.write(to: second, type: .mov)
        try await VideoFixture.write(to: third, type: .m4v)

        func openDocument(_ url: URL) async throws -> VideoView {
            let target = try await NSWorkspace.shared.open([url], withApplicationAt: Bundle.main.bundleURL,
                                                          configuration: NSWorkspace.OpenConfiguration())
            XCTAssertEqual(target.processIdentifier, ProcessInfo.processInfo.processIdentifier)
            try await waitUntil {
                host.session.currentURL?.lastPathComponent == url.lastPathComponent &&
                host.session.folderIndex != nil && viewer.videoView?.controls != nil &&
                viewer.videoView?.player.timeControlStatus == .playing
            }
            let video = try XCTUnwrap(viewer.videoView)
            try await waitUntil { video.player.currentTime().seconds > 0 }
            return video
        }

        let initial = try await openDocument(first)
        window.sendEvent(key(49))
        XCTAssertEqual(initial.player.timeControlStatus, .paused)
        let speed = NSMenuItem()
        speed.representedObject = Float(1.5)
        initial.chooseSpeed(speed)
        initial.player.volume = 0.5
        initial.player.isMuted = true
        let opened = try await openDocument(second)
        XCTAssertNil(initial.player.currentItem)
        XCTAssertEqual(opened.player.rate, 1.5)
        XCTAssertEqual(opened.player.volume, 0.5)
        XCTAssertTrue(opened.player.isMuted)
        window.sendEvent(key(124, flags: .command))
        XCTAssertEqual(host.session.currentURL?.lastPathComponent, third.lastPathComponent)
        try await waitUntil { viewer.videoView?.player.timeControlStatus == .playing }
        XCTAssertEqual(viewer.videoView?.player.rate, 1.5)
        window.sendEvent(key(49))
        window.sendEvent(key(123, flags: .command))
        XCTAssertEqual(host.session.currentURL?.lastPathComponent, second.lastPathComponent)
        try await waitUntil { viewer.videoView?.controls != nil }
        XCTAssertEqual(viewer.videoView?.player.timeControlStatus, .paused)
        window.sendEvent(key(123, flags: .command))
        try await waitUntil { host.session.displayedImage != nil }
        XCTAssertEqual(host.session.currentURL?.lastPathComponent, photo.lastPathComponent)
        let fromPhoto = try await openDocument(third)
        XCTAssertEqual(fromPhoto.player.rate, 1.5)
        XCTAssertEqual(fromPhoto.player.volume, 0.5)
        XCTAssertTrue(fromPhoto.player.isMuted)
    }

    func testModeSwitchKeepsPlayerAndFiltersAutomaticAdvance() async throws {
        let dir = try folder()
        let first = dir.appendingPathComponent("a.mp4")
        let last = dir.appendingPathComponent("c.mov")
        try await VideoFixture.write(to: first, frames: 40)
        try Data().write(to: dir.appendingPathComponent("b.png"))
        try await VideoFixture.write(to: last, type: .mov)
        let prefs = try isolatedPreferences()
        prefs.videoEndMode = .next
        let session = SessionController(preferences: prefs)
        let controller = MainWindowController(session: session, preferences: prefs, initialFiles: [first])
        let viewer = try XCTUnwrap(controller.window?.contentView as? ViewerView)
        controller.showWindow(nil)
        defer { viewer.stopVideo(); controller.close() }
        let video = try XCTUnwrap(viewer.videoView)
        try await waitUntil { video.controls != nil && session.folderIndex != nil }
        XCTAssertEqual(session.folderIndex?.urls, [first, last])
        video.player.pause()
        await video.player.seek(to: CMTime(seconds: 1.5, preferredTimescale: 600),
                                toleranceBefore: .zero, toleranceAfter: .zero)
        prefs.folderBrowsingMode = .photos
        XCTAssertTrue(viewer.videoView === video)
        XCTAssertEqual(video.player.rate, 0)
        XCTAssertEqual(video.player.currentTime().seconds, 1.5, accuracy: 0.05)
        XCTAssertFalse(controller.window!.title.contains(" of "))
        session.playNextVideo { true }
        XCTAssertEqual(session.currentURL, first)
        prefs.folderBrowsingMode = .automatic
        XCTAssertTrue(controller.window!.title.contains("1 of 2"))
        video.player.play()
        try await waitUntil { session.currentURL == last }
        XCTAssertNil(video.player.currentItem)
        XCTAssertTrue(controller.window!.title.contains("2 of 2"))
    }

    func testAdvanceWaitsForListingAndRechecksPlayback() async throws {
        let prefs = try isolatedPreferences()
        prefs.videoEndMode = .next
        let dir = try folder()
        let first = dir.appendingPathComponent("a.mp4")
        let last = dir.appendingPathComponent("c.m4v")
        for file in [first, dir.appendingPathComponent("b.png"), last] { try Data().write(to: file) }
        let session = SessionController(preferences: prefs)
        session.open(url: first, preferences: prefs)
        XCTAssertNil(session.folderIndex)
        session.playNextVideo { true }
        try await waitUntil { session.currentURL == last }
        session.open(url: first, preferences: prefs)
        var ended = true
        session.playNextVideo { ended }
        ended = false
        try await waitUntil { session.folderIndex != nil }
        XCTAssertEqual(session.currentURL, first)
    }

    func testMixedFolderAndRegularFiles() throws {
        let dir = try folder()
        let files = ["a.jpg", "b.MP4", "c.mov", "d.m4v", "e.mkv"].map { dir.appendingPathComponent($0) }
        for file in files { try Data().write(to: file) }
        let subfolder = dir.appendingPathComponent("folder.mov")
        try FileManager.default.createDirectory(at: subfolder, withIntermediateDirectories: false)
        let accepted = SupportedTypeRegistry.sanitizedOpenableURLs(files + [subfolder])
        XCTAssertEqual(accepted.map(\.lastPathComponent), ["a.jpg", "b.MP4", "c.mov", "d.m4v"])
        XCTAssertEqual(accepted.map(SupportedTypeRegistry.isVideo), [false, true, true, true])
        let index = try FolderIndex.build(openedFile: files[1], sortOrder: .strict)
        XCTAssertEqual(index.urls.map(\.lastPathComponent), accepted.map(\.lastPathComponent))
        XCTAssertEqual(index.url(offset: -1)?.lastPathComponent, "a.jpg")
        XCTAssertTrue(index.photoNeighbors(radius: 0, direction: 1).isEmpty)
        XCTAssertEqual(index.photoNeighbors(radius: 4, direction: 1).map(\.lastPathComponent), ["a.jpg"])
        XCTAssertTrue(index.withCurrentIndex(0).photoNeighbors(radius: 4, direction: -1).isEmpty)
        XCTAssertFalse(SupportedTypeRegistry.isVideo(url: dir.appendingPathComponent("a.gif")))
    }

    func testMovieBypassesImageDecoderAndPrint() async throws {
        let url = try folder().appendingPathComponent("test.mp4")
        try Data().write(to: url)
        let prefs = Preferences()
        let session = SessionController(preferences: prefs)
        session.open(url: url, preferences: prefs)
        try await waitUntil { session.folderIndex != nil }
        XCTAssertTrue(session.isVideo)
        XCTAssertNil(session.errorMessage)
        XCTAssertNil(session.displayedImage)
        XCTAssertNil(session.printableImage())
        XCTAssertTrue(session.canShowInfoPanel())
        XCTAssertTrue(session.canMoveCurrentToTrash())
        XCTAssertNil(ImageInfoLoader.load(url: url).dimensionLine)
        let other = try folder().appendingPathComponent("other.mov")
        try Data().write(to: other)
        session.open(url: other, preferences: prefs)
        XCTAssertNil(session.folderIndex)
        session.goNext()
        XCTAssertEqual(session.currentURL, other)
    }

    private func writePhoto(to photo: URL) throws {
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 8, pixelsHigh: 8, bitsPerSample: 8,
                                      samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                      bytesPerRow: 0, bitsPerPixel: 0)!
        try XCTUnwrap(bitmap.representation(using: .png, properties: [:])).write(to: photo)
    }

    func testAutoplayControlsAndSwitchToPhoto() async throws {
        let dir = try folder()
        let movie = dir.appendingPathComponent("a.mp4")
        try await VideoFixture.write(to: movie, frames: 400)
        let photo = dir.appendingPathComponent("b.png")
        try writePhoto(to: photo)
        let prefs = try isolatedPreferences()
        prefs.folderBrowsingMode = .all
        let session = SessionController(preferences: prefs)
        let viewer = ViewerView(session: session)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 640, height: 360),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = viewer
        window.orderFront(nil)
        defer { viewer.stopVideo(); window.orderOut(nil) }
        session.open(url: photo, preferences: prefs)
        try await waitUntil { session.displayedImage != nil && session.folderIndex != nil }
        XCTAssertNil(viewer.videoView)
        XCTAssertTrue(session.folderIndex!.photoNeighbors(radius: 1, direction: 1).isEmpty)
        session.open(url: movie, preferences: prefs)
        let video = try XCTUnwrap(viewer.videoView)
        let player = video.player
        try await waitUntil { player.rate > 0 && !video.subviews.isEmpty && session.folderIndex != nil }
        XCTAssertFalse(video.handleKey(key(46, flags: .command)))
        viewer.keyDown(with: key(49))
        XCTAssertEqual(player.rate, 0)
        viewer.keyDown(with: key(124, flags: .shift))
        try await waitUntil { player.currentTime().seconds >= 15 && player.currentTime().seconds < 16 }
        viewer.keyDown(with: key(123, flags: .shift))
        try await waitUntil { player.currentTime().seconds < 1 }
        await player.seek(to: player.currentItem!.duration, toleranceBefore: .zero, toleranceAfter: .zero)
        XCTAssertEqual(player.currentTime().seconds, player.currentItem!.duration.seconds, accuracy: 0.01)
        viewer.keyDown(with: key(49))
        try await waitUntil { player.rate > 0 && player.currentTime().seconds < 2 }
        viewer.keyDown(with: key(49))
        viewer.keyDown(with: key(125))
        XCTAssertEqual(player.volume, 0.9, accuracy: 0.01)
        viewer.keyDown(with: key(46))
        XCTAssertTrue(player.isMuted)
        viewer.keyDown(with: key(49))
        viewer.keyDown(with: key(124))
        try await waitUntil { player.currentTime().seconds >= 15 }
        XCTAssertEqual(session.currentURL, movie)
        XCTAssertGreaterThan(player.rate, 0)
        viewer.keyDown(with: key(123))
        try await waitUntil { player.currentTime().seconds < 3 }
        XCTAssertEqual(session.currentURL, movie)
        viewer.keyDown(with: key(124, flags: .command))
        XCTAssertNil(player.currentItem)
        XCTAssertNil(viewer.videoView)
        try await waitUntil { session.displayedImage != nil }
        XCTAssertNotNil(session.printableImage())
        viewer.keyDown(with: key(123))
        let released = { [weak transient = viewer.videoView] in transient == nil }
        XCTAssertEqual(viewer.videoView?.player.isMuted, true)
        viewer.keyDown(with: key(124, flags: .command))
        XCTAssertNil(viewer.videoView)
        try await waitUntil(released)
        XCTAssertFalse(session.isVideo)
        XCTAssertNil(session.errorMessage)
    }

    func testControlFocusAndFifteenSecondSteps() async throws {
        let url = try folder().appendingPathComponent("clip.mp4")
        try await VideoFixture.write(to: url, frames: 400)
        let prefs = Preferences()
        let session = SessionController(preferences: prefs)
        let viewer = ViewerView(session: session)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 640, height: 360),
                              styleMask: .titled, backing: .buffered, defer: false)
        window.contentView = viewer
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(viewer)
        defer { viewer.stopVideo(); window.orderOut(nil) }
        session.open(url: url, preferences: prefs)
        let video = try XCTUnwrap(viewer.videoView)
        try await waitUntil { video.controls != nil && video.player.rate > 0 }
        let bar = try XCTUnwrap(video.controls)
        let player = video.player
        window.sendEvent(key(48))
        XCTAssertEqual(bar.focused, .playback)
        window.sendEvent(key(49))
        XCTAssertEqual(player.rate, 0)
        await player.seek(to: .zero, toleranceBefore: .zero, toleranceAfter: .zero)
        window.sendEvent(key(124))
        XCTAssertEqual(bar.focused, .forward)
        window.sendEvent(key(36))
        try await waitUntil { abs(player.currentTime().seconds - 15) < 0.1 }
        window.sendEvent(key(123))
        window.sendEvent(key(123))
        XCTAssertEqual(bar.focused, .back)
        window.sendEvent(key(49))
        try await waitUntil { player.currentTime().seconds < 0.1 }
        window.sendEvent(key(53))
        XCTAssertNil(bar.focused)
        XCTAssertTrue(window.isVisible)
        window.sendEvent(key(124))
        try await waitUntil { abs(player.currentTime().seconds - 15) < 0.1 }
        window.sendEvent(key(123))
        try await waitUntil { player.currentTime().seconds < 0.1 }
        XCTAssertEqual(session.currentURL, url)
        XCTAssertFalse(video.handleKey(key(124, flags: .command)))
        window.sendEvent(key(48, flags: .shift))
        XCTAssertEqual(bar.focused, .timeline)
        window.sendEvent(key(126))
        try await waitUntil { abs(player.currentTime().seconds - 15) < 0.1 }
        window.sendEvent(key(125))
        try await waitUntil { player.currentTime().seconds < 0.1 }
        window.sendEvent(key(124))
        XCTAssertEqual(bar.focused, .volume)
        window.sendEvent(key(125))
        XCTAssertEqual(player.volume, 0.95, accuracy: 0.01)
        window.sendEvent(key(36))
        XCTAssertTrue(player.isMuted)
        window.sendEvent(key(53))
        XCTAssertNil(bar.focused)
        let mute = try XCTUnwrap(bar.volume.superview)
        XCTAssertFalse(mute.isHidden)
        bar.setHover(.forward)
        XCTAssertTrue(bar.holdsControls)
        bar.setHover(nil)
        try await Task.sleep(for: .milliseconds(3200))
        XCTAssertFalse(bar.isHidden, "Pause should keep the controls visible")
        XCTAssertTrue(mute.isHidden)
    }

    private func click(in window: NSWindow, at point: NSPoint, count: Int) throws {
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let event = try XCTUnwrap(NSEvent.mouseEvent(
                with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: count, pressure: 1))
            window.sendEvent(event)
        }
    }

    func testLaunchMenusAndOnDemandFolderWarning() async throws {
        let menu = try XCTUnwrap(NSApp.mainMenu)
        let file = try XCTUnwrap(menu.items.compactMap(\.submenu).first { $0.title == "File" })
        XCTAssertEqual(file.item(withTitle: "Open…")?.keyEquivalent, "o")
        XCTAssertTrue(file.item(withTitle: "Resume Last Audio")?.target === NSApp.delegate)
        XCTAssertEqual(NSApp.windowsMenu?.item(withTitle: "Close")?.keyEquivalent, "w")

        let url = try folder().appendingPathComponent("clip.mp4")
        try await VideoFixture.write(to: url)
        let prefs = try isolatedPreferences()
        let session = SessionController(preferences: prefs)
        let viewer = ViewerView(session: session)
        defer { viewer.stopVideo() }
        func notices() -> [NSTextField] { viewer.subviews.compactMap { $0 as? NSTextField } }

        session.open(url: url, preferences: prefs)
        let video = try XCTUnwrap(viewer.videoView)
        XCTAssertTrue(notices().isEmpty)
        session.folderListingFailed(for: url)
        try await waitUntil { notices().count == 1 }
        let notice = try XCTUnwrap(notices().first)
        XCTAssertEqual(notice.stringValue, session.noticeMessage)
        XCTAssertFalse(notice.isHidden)
        XCTAssertTrue(viewer.videoView === video)
        session.open(url: url, preferences: prefs)
        XCTAssertNil(notice.superview)
        XCTAssertTrue(notices().isEmpty)
    }

    func testInitialVideoAndSmoothTimeline() async throws {
        let file = try folder().appendingPathComponent("short.mp4")
        try await VideoFixture.write(to: file)
        let prefs = try isolatedPreferences()
        let session = SessionController(preferences: prefs)
        let controller = MainWindowController(session: session, preferences: prefs, initialFiles: [file])
        let window = try XCTUnwrap(controller.window)
        let viewer = try XCTUnwrap(window.contentView as? ViewerView)
        let video = try XCTUnwrap(viewer.videoView)
        defer { viewer.stopVideo(); controller.close() }
        XCTAssertFalse(video.timelineRunning)
        controller.showWindow(nil)
        try await waitUntil { video.timelineRunning }
        XCTAssertEqual(video.frame, viewer.bounds)
        let bar = try XCTUnwrap(video.controls)
        let slider = try XCTUnwrap(bar.subviews.flatMap(\.subviews).compactMap { $0 as? NSSlider }.first)
        for rate in [Float(1), 0.5, 2] {
            video.player.rate = rate
            var positions = Set<Double>()
            let start = ProcessInfo.processInfo.systemUptime
            for _ in 0..<90 {
                try await Task.sleep(for: .milliseconds(5))
                positions.insert(slider.doubleValue)
            }
            let elapsed = ProcessInfo.processInfo.systemUptime - start
            print("Timeline at \(rate)x: \(positions.count) distinct positions in \(elapsed) s")
            XCTAssertGreaterThan(positions.count, 10)
            XCTAssertEqual(slider.doubleValue, video.player.currentTime().seconds, accuracy: 0.12)
        }
        slider.isHighlighted = true
        slider.doubleValue = 5
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(slider.doubleValue, 5)
        slider.isHighlighted = false
        video.player.pause()
        try await waitUntil { !video.timelineRunning }
        await video.player.seek(to: CMTime(seconds: 1.5, preferredTimescale: 600),
                                toleranceBefore: .zero, toleranceAfter: .zero)
        try await waitUntil { abs(slider.doubleValue - 1.5) < 0.05 }
        video.player.play()
        try await waitUntil { video.timelineRunning }
        viewer.stopVideo()
        XCTAssertFalse(video.timelineRunning)
    }

    func testVideoSurfaceGesturesExcludeControls() async throws {
        let url = try folder().appendingPathComponent("clip.mp4")
        try await VideoFixture.write(to: url)
        let frame = NSRect(x: 0, y: 0, width: 640, height: 360)
        let window = CountingWindow(contentRect: frame, styleMask: .titled, backing: .buffered, defer: false)
        let video = VideoView(url: url, frame: frame)
        window.contentView?.addSubview(video)
        window.orderFront(nil)
        defer { video.stop(); window.orderOut(nil) }
        video.start()
        try await waitUntil { video.controls != nil }
        video.player.pause()
        let bar = try XCTUnwrap(video.controls)
        window.contentView?.layoutSubtreeIfNeeded()
        let center = video.convert(NSPoint(x: 320, y: 190), to: nil)
        func event(_ point: NSPoint, count: Int = 2, type: NSEvent.EventType = .leftMouseDown) throws -> NSEvent {
            try XCTUnwrap(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [],
                                            timestamp: 0, windowNumber: window.windowNumber, context: nil,
                                            eventNumber: 0, clickCount: count, pressure: 1))
        }
        func singleClick(_ point: NSPoint) throws {
            video.mouseDown(with: try event(point, count: 1))
            video.mouseUp(with: try event(point, count: 1, type: .leftMouseUp))
        }
        func waitForClick() async throws {
            try await Task.sleep(for: .seconds(NSEvent.doubleClickInterval + 0.1))
        }
        try singleClick(center)
        XCTAssertEqual(video.player.rate, 0)
        try await waitUntil { video.player.rate > 0 }
        try singleClick(center)
        try await waitUntil { video.player.rate == 0 }
        XCTAssertEqual(window.toggles, 0)
        try singleClick(center)
        video.mouseDown(with: try event(center))
        video.mouseUp(with: try event(center, type: .leftMouseUp))
        try await waitForClick()
        XCTAssertEqual(video.player.rate, 0)
        XCTAssertEqual(window.toggles, 1)
        video.mouseDown(with: try event(center, count: 3))
        XCTAssertEqual(window.toggles, 1)
        // Exercise the gesture handler at the play button and the timeline.
        for y in [74.0, 17.0] {
            let point = bar.convert(NSPoint(x: bar.bounds.midX, y: y), to: nil)
            let input = try event(point)
            video.mouseDown(with: input)
            video.smartMagnify(with: input)
            try singleClick(point)
            try await waitForClick()
            XCTAssertEqual(video.player.rate, 0)
        }
        XCTAssertEqual(window.toggles, 1)
        try singleClick(center)
        video.smartMagnify(with: try event(center))
        try await waitForClick()
        XCTAssertEqual(window.toggles, 2)
        XCTAssertEqual(video.player.rate, 0)
        video.mouseDown(with: try event(center, count: 1))
        video.mouseDragged(with: try event(.zero, count: 1, type: .leftMouseDragged))
        video.mouseUp(with: try event(center, count: 1, type: .leftMouseUp))
        try await waitForClick()
        XCTAssertEqual(video.player.rate, 0)
        try singleClick(center)
        XCTAssertTrue(video.handleKey(key(49)))
        try await waitForClick()
        XCTAssertGreaterThan(video.player.rate, 0)
    }

    /// This opt-in test changes Spaces and requires a foreground desktop.
    func testFullScreenPlaybackOnDesktop() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["JV_FULLSCREEN_TEST"] == "1")
        let url = try folder().appendingPathComponent("clip.mp4")
        try await VideoFixture.write(to: url, frames: 400)
        let prefs = Preferences()
        let session = SessionController(preferences: prefs)
        let controller = MainWindowController(session: session, preferences: prefs)
        let window = try XCTUnwrap(controller.window)
        let viewer = try XCTUnwrap(window.contentView as? ViewerView)
        NSApp.activate(ignoringOtherApps: true)
        controller.showWindow(nil)
        defer { viewer.stopVideo(); controller.close() }
        session.open(url: url, preferences: prefs)
        let video = try XCTUnwrap(viewer.videoView)
        try await waitUntil { video.controls != nil && video.player.rate > 0 }
        let bar = try XCTUnwrap(video.controls)
        // A pointer over the transport intentionally prevents auto-hide. Place it
        // over the picture and restore it unless the user moved it during the test.
        let original = try XCTUnwrap(CGEvent(source: nil)?.location)
        let screen = try XCTUnwrap(window.screen)
        let desktop = try XCTUnwrap(NSScreen.screens.first)
        let center = CGPoint(x: screen.frame.midX, y: desktop.frame.maxY - screen.frame.midY)
        CGWarpMouseCursorPosition(center)
        defer {
            if CGEvent(source: nil)?.location == center { CGWarpMouseCursorPosition(original) }
        }
        let entered = expectation(forNotification: NSWindow.didEnterFullScreenNotification, object: window)
        func clickVideo(twice: Bool) throws {
            let point = video.convert(NSPoint(x: video.bounds.midX, y: video.bounds.midY), to: nil)
            try click(in: window, at: point, count: 1)
            if twice { try click(in: window, at: point, count: 2) }
        }
        try clickVideo(twice: true)
        await fulfillment(of: [entered], timeout: 8)
        XCTAssertTrue(window.isKeyWindow)
        XCTAssertTrue(window.styleMask.contains(.fullScreen))
        try await waitUntil { bar.isHidden }
        XCTAssertFalse(video.timelineRunning)
        XCTAssertTrue(video.cursorHidden)
        video.mouseMoved(with: try XCTUnwrap(NSEvent.mouseEvent(
            with: .mouseMoved, location: .zero, modifierFlags: [], timestamp: 0,
            windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 0, pressure: 0)))
        XCTAssertFalse(video.cursorHidden)
        XCTAssertFalse(bar.isHidden)
        XCTAssertTrue(video.timelineRunning)
        XCTAssertGreaterThan(video.player.rate, 0)
        try clickVideo(twice: false)
        try await waitUntil { video.player.rate == 0 }
        let windowed = expectation(forNotification: NSWindow.didExitFullScreenNotification, object: window)
        try clickVideo(twice: true)
        await fulfillment(of: [windowed], timeout: 8)
        XCTAssertTrue(window.isVisible)
        XCTAssertFalse(window.styleMask.contains(.fullScreen))
        XCTAssertEqual(video.player.rate, 0)
        try clickVideo(twice: false)
        try await waitUntil { video.player.rate > 0 }
        let reentered = expectation(forNotification: NSWindow.didEnterFullScreenNotification, object: window)
        try clickVideo(twice: true)
        await fulfillment(of: [reentered], timeout: 8)
        try await waitUntil { bar.isHidden }
        XCTAssertTrue(video.cursorHidden)
        window.sendEvent(key(48))
        XCTAssertFalse(video.cursorHidden)
        XCTAssertEqual(bar.focused, .playback)
        let exited = expectation(forNotification: NSWindow.didExitFullScreenNotification, object: window)
        window.sendEvent(key(53))
        await fulfillment(of: [exited], timeout: 8)
        XCTAssertTrue(window.isVisible)
        XCTAssertFalse(window.styleMask.contains(.fullScreen))
        XCTAssertNil(bar.focused)
        XCTAssertFalse(video.cursorHidden)
        XCTAssertTrue(video.player.rate > 0)
        XCTAssertEqual(session.currentURL, url)
    }

    /// Measure the bright symbol itself, excluding the circular button border.
    /// The bounding box alone includes the arrowhead above the dial.
    private func checkSeekSymbols(_ buttons: [NSView]) throws {
        for button in buttons {
            let rep = try XCTUnwrap(button.bitmapImageRepForCachingDisplay(in: button.bounds))
            button.cacheDisplay(in: button.bounds, to: rep)
            let scale = CGFloat(rep.pixelsWide) / button.bounds.width
            var sum = CGPoint.zero
            var count: CGFloat = 0
            for y in 0..<rep.pixelsHigh {
                for x in 0..<rep.pixelsWide {
                    let dx = (CGFloat(x) + 0.5) / scale - button.bounds.midX
                    let dy = (CGFloat(y) + 0.5) / scale - button.bounds.midY
                    guard hypot(dx, dy) < 13,
                          let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB),
                          c.redComponent * c.alphaComponent > 0.56 else { continue }
                    sum.x += dx
                    sum.y += dy
                    count += 1
                }
            }
            guard count > 0 else { return XCTFail("Missing seek symbol") }
            let tolerance: CGFloat = scale >= 2 ? 0.65 : 1
            XCTAssertEqual(sum.x / count, 0, accuracy: tolerance)
            XCTAssertEqual(sum.y / count, 0, accuracy: tolerance)
        }
    }

    func testOverlayControls() async throws {
        let url = try folder().appendingPathComponent("clip.mp4")
        try await VideoFixture.write(to: url)
        let frame = NSRect(x: 0, y: 0, width: 640, height: 360)
        let window = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
        let video = VideoView(url: url, frame: frame)
        video.canSwitchVideo = { true }
        window.contentView?.addSubview(video)
        window.orderFront(nil)
        defer { video.stop(); window.orderOut(nil) }
        video.start()
        try await waitUntil { !video.subviews.isEmpty && video.player.rate > 0 }
        let bar = try XCTUnwrap(video.subviews.first)
        let picker = try XCTUnwrap(bar.subviews.flatMap(\.subviews).compactMap { $0 as? AVRoutePickerView }.first)
        XCTAssertTrue(picker.player === video.player)
        XCTAssertTrue(video.player.allowsExternalPlayback)
        let item = NSMenuItem()
        item.representedObject = Float(1.5)
        video.chooseSpeed(item)
        XCTAssertEqual(video.player.rate, 1.5)
        video.player.pause()
        item.representedObject = Float(1.25)
        video.chooseSpeed(item)
        XCTAssertEqual(video.player.rate, 0)
        video.player.play()
        try await waitUntil { video.player.rate == 1.25 }
        picker.delegate?.routePickerViewWillBeginPresentingRoutes?(picker)
        try await Task.sleep(for: .milliseconds(3200))
        XCTAssertFalse(bar.isHidden)
        picker.delegate?.routePickerViewDidEndPresentingRoutes?(picker)
        XCTAssertTrue(video.handleKey(key(48)))
        video.controls?.setHover(.forward)
        for width in [640, 432, 431, 320, 640] {
            window.setContentSize(NSSize(width: width, height: 360))
            try await Task.sleep(for: .milliseconds(50))
            window.contentView?.layoutSubtreeIfNeeded()
            XCTAssertEqual(video.frame.width, CGFloat(width))
            XCTAssertEqual(bar.frame.width, min(540, CGFloat(width - 16)))
            XCTAssertEqual(bar.bounds.height, width < 432 ? 148 : 100)
            let transport = try XCTUnwrap(bar.subviews.compactMap { $0 as? NSStackView }.first { $0.arrangedSubviews.count == 5 })
            let items = transport.arrangedSubviews
            XCTAssertEqual(items[2].convert(items[2].bounds, to: bar).midX, bar.bounds.midX, accuracy: 0.5)
            try checkSeekSymbols([items[1], items[3]])
            for button in items {
                XCTAssertEqual(button.bounds.width, button.bounds.height, accuracy: 0.5)
                let center = button.convert(button.bounds, to: bar)
                XCTAssertEqual(center.midY, 74, accuracy: 0.5)
                XCTAssertTrue(bar.bounds.contains(center))
                let point = bar.convert(NSPoint(x: center.midX, y: center.midY), to: video.superview)
                XCTAssertTrue(video.hitTest(point) === button, "Button covered at width \(width)")
            }
            if let destination = ProcessInfo.processInfo.environment["JV_PREVIEW"],
               let rep = bar.bitmapImageRepForCachingDisplay(in: bar.bounds) {
                bar.cacheDisplay(in: bar.bounds, to: rep)
                let file = URL(fileURLWithPath: destination).appendingPathComponent("view-\(width).png")
                try rep.representation(using: .png, properties: [:])?.write(to: file)
            }
            for (index, control) in bar.subviews.enumerated() {
                XCTAssertTrue(bar.bounds.contains(control.frame))
                for other in bar.subviews.dropFirst(index + 1) {
                    XCTAssertFalse(control.frame.intersects(other.frame))
                }
            }
        }
        if let destination = ProcessInfo.processInfo.environment["JV_PREVIEW"] {
            video.controls?.setHover(nil)
            _ = video.handleKey(key(53))
            video.player.pause()
            item.representedObject = Float(1)
            video.chooseSpeed(item)
            _ = video.handleKey(key(46))
            try await Task.sleep(for: .milliseconds(300))
            window.contentView?.layoutSubtreeIfNeeded()
            let rep = try XCTUnwrap(bar.bitmapImageRepForCachingDisplay(in: bar.bounds))
            bar.cacheDisplay(in: bar.bounds, to: rep)
            let file = URL(fileURLWithPath: destination).appendingPathComponent("paused.png")
            try rep.representation(using: .png, properties: [:])?.write(to: file)
        }
        video.stop()
        XCTAssertNil(picker.player)
    }

    func testMovieInfoAndTimeFormatting() async throws {
        let movie = try folder().appendingPathComponent("clip.mp4")
        try await VideoFixture.write(to: movie)
        let info = await VideoInfoLoader.load(ImageInfoLoader.load(url: movie))
        XCTAssertEqual(info.duration, "0:09")
        XCTAssertEqual(info.dimensionLine, "160 × 90")
        XCTAssertEqual(VideoInfoLoader.timestamp(3661.9), "1:01:01")
    }

    func testBrokenVideoAndStaleCallbacks() async throws {
        let dir = try folder()
        let prefs = Preferences()
        let session = SessionController(preferences: prefs)
        let viewer = ViewerView(session: session)
        let bad = dir.appendingPathComponent("a.mov")
        let next = dir.appendingPathComponent("b.mp4")
        try Data("invalid".utf8).write(to: bad)
        try Data().write(to: next)
        session.open(url: bad, preferences: prefs)
        try await waitUntil { session.errorMessage != nil && viewer.videoView == nil && session.folderIndex != nil }
        session.goNext()
        XCTAssertEqual(session.currentURL?.lastPathComponent, "b.mp4")
        let previous = try XCTUnwrap(viewer.videoView)
        session.goPrevious()
        XCTAssertNil(previous.player.currentItem)
        XCTAssertNil(previous.onReady)
        XCTAssertNil(previous.onError)
        viewer.stopVideo()
    }
}

@MainActor
private final class CountingWindow: NSWindow {
    private(set) var toggles = 0

    override func toggleFullScreen(_ sender: Any?) { toggles += 1 }
}
