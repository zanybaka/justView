import AVFoundation
import AppKit
import XCTest

@testable import justView

@MainActor
final class AudioTests: XCTestCase {
    func testMediaPointerFeedbackAndNativeHitTargets() async throws {
        let view = AudioView(frame: NSRect(x: 0, y: 0, width: 1120, height: 670))
        let window = NSWindow(contentRect: view.bounds, styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = view
        defer {
            view.close()
            window.orderOut(nil)
        }
        view.open(try fixtures())
        try await waitFor { view.playback.visualReady && view.playback.duration > 0 }
        view.layoutSubtreeIfNeeded()
        let slider = try XCTUnwrap(view.subviews.compactMap { $0 as? MediaSlider }.first)
        try await waitFor { slider.isEnabled }
        let route = try XCTUnwrap(view.subviews.compactMap { $0 as? AirPlayButton }.first)
        func event(_ control: NSView, _ type: NSEvent.EventType, _ fraction: CGFloat = 0.5) throws -> NSEvent {
            let pt = control.convert(
                NSPoint(x: control.bounds.width * fraction, y: control.bounds.midY), to: nil)
            return try XCTUnwrap(
                NSEvent.enterExitEvent(
                    with: type, location: pt, modifierFlags: [], timestamp: 0,
                    windowNumber: window.windowNumber, context: nil, eventNumber: 1, trackingNumber: 0,
                    userData: nil))
        }
        func checkNeutralFill(_ control: NSView) throws {
            let bitmap = try XCTUnwrap(control.bitmapImageRepForCachingDisplay(in: control.bounds))
            control.cacheDisplay(in: control.bounds, to: bitmap)
            // Sample inside the top edge, away from the track and the AirPlay glyph.
            let pixel = try XCTUnwrap(bitmap.colorAt(x: bitmap.pixelsWide / 2, y: bitmap.pixelsHigh / 8))
            let color = try XCTUnwrap(pixel.usingColorSpace(.sRGB))
            XCTAssertGreaterThan(color.alphaComponent, 0.1)
            XCTAssertEqual(color.redComponent, color.greenComponent, accuracy: 0.04)
            XCTAssertEqual(color.redComponent, color.blueComponent, accuracy: 0.04)
        }
        let enter = try event(slider, .mouseEntered, 0.25)
        XCTAssertTrue(view.hitTest(enter.locationInWindow) === slider)
        slider.mouseEntered(with: enter)
        try checkNeutralFill(slider)
        let initial = try XCTUnwrap(slider.previewX)
        let move = try XCTUnwrap(
            NSEvent.mouseEvent(
                with: .mouseMoved,
                location: try event(slider, .mouseEntered, 0.7).locationInWindow, modifierFlags: [],
                timestamp: 0,
                windowNumber: window.windowNumber, context: nil, eventNumber: 2, clickCount: 0, pressure: 0))
        slider.mouseMoved(with: move)
        XCTAssertGreaterThan(try XCTUnwrap(slider.previewX), initial)
        slider.mouseExited(with: try event(slider, .mouseExited))
        XCTAssertNil(slider.previewX)
        slider.isEnabled = false
        slider.mouseEntered(with: enter)
        XCTAssertNil(slider.previewX)
        let hover = try event(route, .mouseEntered)
        let native = try XCTUnwrap(view.hitTest(hover.locationInWindow))
        XCTAssertTrue(native.isDescendant(of: route))
        XCTAssertFalse(native === route)
        route.mouseEntered(with: hover)
        XCTAssertTrue(route.hovering)
        try checkNeutralFill(route)
        XCTAssertTrue(view.hitTest(hover.locationInWindow) === native)
        route.mouseExited(with: try event(route, .mouseExited))
        XCTAssertFalse(route.hovering)
    }

    private func fixtures() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(
            UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        addTeardownBlock { try FileManager.default.removeItem(at: root) }
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 16000, channels: 1))
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 64000))
        buffer.frameLength = 64000
        memset(buffer.floatChannelData![0], 0, 64000 * 4)
        for n in [10, 1, 2] {
            let file = try AVAudioFile(
                forWriting: root.appendingPathComponent("Track \(n).wav"), settings: format.settings)
            try file.write(from: buffer)
        }
        return root
    }

    private func waitFor(_ condition: () -> Bool, file: StaticString = #filePath, line: UInt = #line)
        async throws
    {
        for _ in 0..<250 {
            if condition() { return }
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTFail("Timed out", file: file, line: line)
    }

    func testOpeningFromMiddleAndMixedFolderIsolation() async throws {
        let root = try fixtures()
        let jpg = root.appendingPathComponent("photo.jpg")
        let movie = root.appendingPathComponent("movie.mp4")
        for u in [jpg, movie, root.appendingPathComponent(".hidden.mp3")] { try Data().write(to: u) }
        try FileManager.default.createDirectory(
            at: root.appendingPathComponent("directory.mp3"), withIntermediateDirectories: false)
        let track = root.appendingPathComponent("Track 2.wav")
        let source = try AudioSource.load(track)
        XCTAssertEqual(source.start, 1)
        XCTAssertEqual(source.urls.map(\.lastPathComponent), ["Track 1.wav", "Track 2.wav", "Track 10.wav"])
        XCTAssertEqual(try AudioSource.load(root).start, 0)
        XCTAssertEqual(
            try FolderIndex.build(openedFile: jpg, sortOrder: .finder).urls.map(\.lastPathComponent).sorted(),
            ["movie.mp4", "photo.jpg"])
        XCTAssertFalse(AudioSource.canOpen(movie))
        XCTAssertFalse(SupportedTypeRegistry.isSupported(url: track))
        XCTAssertFalse(AudioSource.canOpen(URL(string: "https://example.org/song.mp3")!))
        XCTAssertTrue(
            Set(SupportedTypeRegistry.defaultViewerUTIs).isDisjoint(with: SupportedTypeRegistry.audioUTIs))
    }

    func testLocalPlaylistUTF8BOMOrderRepeatsMissingAndNoRewrite() async throws {
        let root = try fixtures()
        let first = root.appendingPathComponent("Track 1.wav")
        let text =
            "\u{FEFF}#EXTM3U\r\n#EXTINF:4,Example\r\nTrack 10.wav\r\n\(first.path)\n\(first.absoluteString)\nmissing.mp3\nhttps://example.org/track.wav\nfile://server/helper.wav\n"
        for ext in ["m3u8", "M3U"] {
            let url = root.appendingPathComponent("local." + ext)
            try text.write(to: url, atomically: true, encoding: .utf8)
            let source = try AudioSource.load(url)
            XCTAssertTrue(source.playlist)
            XCTAssertEqual(source.skipped, 3)
            XCTAssertEqual(
                source.urls.map(\.lastPathComponent), ["Track 10.wav", "Track 1.wav", "Track 1.wav"])
            var q = AudioQueue(source)
            q.dismiss(1)
            XCTAssertEqual(q.visible, [0, 2])
            XCTAssertTrue(q.step(1, wrap: false))
            XCTAssertEqual(q.current, 2)
            XCTAssertFalse(q.step(1, wrap: false))
            q.undo()
            XCTAssertEqual(q.visible, [0, 1, 2])
            XCTAssertEqual(try Data(contentsOf: url), Data(text.utf8))
        }
    }

    func testHideRestoreAndFavourites() async throws {
        let root = try fixtures()
        var queue = AudioQueue(try AudioSource.load(root))
        queue.toggleFavourite(0)
        queue.toggleFavourite(0)
        XCTAssertFalse(queue.isFavourite(0))
        queue.toggleFavourite(0)
        queue.select(1)
        queue.toggleFavourite(1)
        queue.dismiss(1)
        XCTAssertEqual(queue.current, 2)
        XCTAssertEqual(queue.hidden, [1])
        queue.toggleFavourites()
        XCTAssertEqual(queue.visible, [0, 1])
        queue.dismiss(0)
        XCTAssertEqual(queue.current, 1)
        queue.undo()
        XCTAssertEqual(queue.visible, [0, 1])
        queue.toggleFavourites()
        XCTAssertEqual(queue.current, 2)
        XCTAssertEqual(queue.visible, [0, 2])
        queue.dismiss(2)
        queue.dismiss(0)
        XCTAssertNil(queue.current)
        queue.restore(1)
        XCTAssertEqual(queue.current, 1)
        queue.dismiss(1, trashedFile: true)
        XCTAssertFalse(queue.canUndo)
        XCTAssertFalse(queue.favourites.contains(1))
        XCTAssertEqual(try AudioSource.load(root).urls.count, 3)
    }

    func testPauseSeekNextAutoStopAndReplace() async throws {
        let root = try fixtures()
        let p = AudioPlayback()
        defer { p.close() }
        p.player.isMuted = true
        p.open(root.appendingPathComponent("Track 10.wav"))
        p.open(root)
        try await waitFor {
            p.queue?.visible.count == 3 && p.player.currentTime().seconds > 0.04 && p.levels.count == 90
        }
        // A direct open is remembered even if the directory scan was superseded.
        XCTAssertEqual(p.queue?.current, 2)
        p.select(0)
        try await waitFor { p.player.currentTime().seconds > 0.04 && p.duration > 3.9 }
        XCTAssertEqual(p.queue?.current, 0)
        p.toggle()
        p.seek(1)
        try await waitFor { abs(p.player.currentTime().seconds - 1) < 0.08 }
        p.setRate(1.5)
        p.player.volume = 0.32
        p.step(1)
        XCTAssertFalse(p.playing)
        p.toggle()
        try await waitFor { p.player.rate == 1.5 && p.duration > 3.9 }
        p.seek(3.83)
        try await waitFor { p.queue?.current == 2 && p.duration > 3.9 }
        XCTAssertEqual(p.player.rate, 1.5)
        XCTAssertEqual(p.player.volume, 0.32, accuracy: 0.01)
        p.seek(3.8)
        try await waitFor { !p.playing }
        XCTAssertEqual(p.queue?.current, 2)
        p.close()
        XCTAssertNil(p.player.currentItem)
    }

    func testSwitchVideoToAudioAndBackWithoutOverlappingPlayers() async throws {
        let root = try fixtures()
        let movie = root.appendingPathComponent("film.mp4")
        try await VideoFixture.write(to: movie)
        let pref = Preferences()
        let session = SessionController(preferences: pref)
        let controller = MainWindowController(session: session, preferences: pref, initialFiles: [movie])
        let viewer = try XCTUnwrap(controller.window?.contentView as? ViewerView)
        XCTAssertNotNil(viewer.videoView)
        controller.openAudio(root)
        let audio = try XCTUnwrap(controller.audioView)
        defer {
            controller.leaveAudio()
            viewer.stopVideo()
        }
        XCTAssertNil(viewer.videoView)
        XCTAssertNil(session.currentURL)
        try await waitFor { audio.list.rows.count == 3 && audio.playback.playing }
        controller.leaveAudio()
        XCTAssertNil(audio.playback.player.currentItem)
        XCTAssertTrue(controller.window?.contentView === viewer)
        session.open(url: movie, preferences: pref)
        XCTAssertNotNil(viewer.videoView)
        XCTAssertNil(controller.audioView)
    }

    func testLayoutsAndAnimatedHide() async throws {
        let root = try fixtures()
        let view = AudioView(frame: NSRect(x: 0, y: 0, width: 1120, height: 670))
        let window = NSWindow(
            contentRect: view.frame, styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.contentView = view
        defer {
            view.close()
            window.orderOut(nil)
        }
        view.applyStyle(.minimal, persist: false)
        view.open(root)
        try await waitFor { view.list.rows.count == 3 && view.playback.levels.count == 90 }
        for size in [NSSize(width: 825, height: 530), NSSize(width: 1440, height: 932)] {
            window.setContentSize(size)
            for style in AudioStyle.allCases {
                view.applyStyle(style, persist: false)
                view.layoutSubtreeIfNeeded()
                XCTAssertTrue(view.bounds.contains(view.list.frame))
                let controls = view.subviews.compactMap { $0 as? AudioButton }
                for (i, c) in controls.enumerated() {
                    XCTAssertFalse(c.frame.intersects(view.list.frame))
                    for other in controls.dropFirst(i + 1) {
                        XCTAssertFalse(
                            c.frame.intersects(other.frame), "\(c.toolTip ?? "") / \(other.toolTip ?? "")")
                    }
                }
            }
        }
        view.list.dismissRow(0)
        try await Task.sleep(for: .milliseconds(280))
        XCTAssertEqual(view.list.rows, [1, 2])
        XCTAssertEqual(view.list.table.numberOfRows, 2)
        XCTAssertEqual(view.playback.queue?.current, 1)
        view.playback.edit { $0.undo() }
        XCTAssertEqual(view.list.rows, [0, 1, 2])
        view.close()
    }

    func testEmbeddedCoverAndTagsInLocalFile() async throws {
        let root = try fixtures()
        let input = root.appendingPathComponent("Track 2.wav")
        let m4a = root.appendingPathComponent("Cover.m4a")
        let export = try XCTUnwrap(
            AVAssetExportSession(asset: AVURLAsset(url: input), presetName: AVAssetExportPresetAppleM4A))
        let thumbnail = try XCTUnwrap(
            NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: 64, pixelsHigh: 64, bitsPerSample: 8, samplesPerPixel: 3,
                hasAlpha: false, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        let image = AVMutableMetadataItem()
        image.identifier = .commonIdentifierArtwork
        image.dataType = kCMMetadataBaseDataType_JPEG as String
        image.value = try XCTUnwrap(thumbnail.representation(using: .jpeg, properties: [:])) as NSData
        let title = AVMutableMetadataItem()
        title.identifier = .commonIdentifierTitle
        title.value = "Sample" as NSString
        export.metadata = [title, image]
        try await export.export(to: m4a, as: .m4a)
        let tags = await AudioTags.read(m4a, artwork: true)
        XCTAssertEqual(tags.title, "Sample")
        XCTAssertEqual(tags.art?.width, 64)
        XCTAssertGreaterThan(tags.duration, 3)
        let light = await AudioTags.read(m4a, artwork: false)
        XCTAssertNil(light.art)
    }

    func testKeyboardFocusListToggleAndHideButton() async throws {
        let root = try fixtures()
        let view = AudioView(frame: NSRect(x: 0, y: 0, width: 1120, height: 670))
        let window = NSWindow(
            contentRect: view.frame, styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.contentView = view
        defer {
            view.close()
            window.orderOut(nil)
        }
        view.open(root.appendingPathComponent("Track 2.wav"))
        try await waitFor { view.list.rows.count == 3 }
        view.layoutSubtreeIfNeeded()
        func key(_ code: UInt16, _ flags: NSEvent.ModifierFlags = []) throws {
            let event = try XCTUnwrap(
                NSEvent.keyEvent(
                    with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0,
                    windowNumber: window.windowNumber, context: nil, characters: "",
                    charactersIgnoringModifiers: "", isARepeat: false, keyCode: code))
            XCTAssertTrue(view.handle(event))
        }
        try key(49)
        XCTAssertFalse(view.playback.playing)
        try key(124, .command)
        XCTAssertEqual(view.playback.queue?.current, 2)
        try key(126)
        try key(36)
        XCTAssertEqual(view.playback.queue?.current, 1)
        XCTAssertTrue(view.playback.playing)
        try key(37)
        XCTAssertTrue(view.list.isHidden)
        try key(37)
        XCTAssertFalse(view.list.isHidden)
        let row = try XCTUnwrap(view.list.table.view(atColumn: 0, row: 0, makeIfNecessary: true))
        let hide = try XCTUnwrap(row.subviews.compactMap { $0 as? AudioButton }.first { $0.toolTip == "Hide" })
        hide.performClick(nil)
        try await Task.sleep(for: .milliseconds(250))
        XCTAssertEqual(view.list.rows, [1, 2])
        XCTAssertEqual(view.playback.queue?.current, 1)
        try key(6, .command)
        XCTAssertEqual(view.list.rows, [0, 1, 2])
        XCTAssertEqual(try AudioSource.load(root).urls.count, 3)
    }

    func testAudioThroughLaunchServices() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["JV_OPEN_TEST"] == "1")
        let root = try fixtures()
        let movie = root.appendingPathComponent("clip.mp4")
        let playlist = root.appendingPathComponent("Album.m3u8")
        try await VideoFixture.write(to: movie)
        try "Track 10.wav\nTrack 1.wav\n".write(to: playlist, atomically: true, encoding: .utf8)
        let viewer = try XCTUnwrap(NSApp.windows.compactMap { $0.contentView as? ViewerView }.first)
        let window = try XCTUnwrap(viewer.window)
        let controller = try XCTUnwrap(window.windowController as? MainWindowController)
        defer {
            controller.leaveAudio()
            viewer.stopVideo()
        }
        func deliver(_ url: URL) async throws {
            let target = try await NSWorkspace.shared.open(
                [url], withApplicationAt: Bundle.main.bundleURL, configuration: NSWorkspace.OpenConfiguration())
            XCTAssertEqual(target.processIdentifier, ProcessInfo.processInfo.processIdentifier)
        }
        try await deliver(root.appendingPathComponent("Track 2.wav"))
        try await waitFor {
            controller.audioView?.list.rows.count == 3 && controller.audioView?.playback.player.rate == 1
        }
        let audio = try XCTUnwrap(controller.audioView)
        XCTAssertEqual(audio.playback.queue?.current, 1)
        XCTAssertEqual(window.title, "Track 2.wav")
        try await deliver(playlist)
        try await waitFor { audio.list.rows.count == 2 && window.title == "Track 10.wav" }
        XCTAssertTrue(audio.playback.queue?.isPlaylist == true)
        try await deliver(movie)
        try await waitFor { viewer.videoView?.player.rate == 1 }
        XCTAssertNil(audio.playback.player.currentItem)
        XCTAssertTrue(window.contentView === viewer)
    }

    func testAudioFullScreenAndEscapeOnDesktop() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["JV_FULLSCREEN_TEST"] == "1")
        let root = try fixtures()
        let preferences = Preferences()
        let controller = MainWindowController(
            session: SessionController(preferences: preferences), preferences: preferences)
        controller.openAudio(root)
        let window = try XCTUnwrap(controller.window)
        let view = try XCTUnwrap(controller.audioView)
        controller.showWindow(nil)
        defer {
            controller.leaveAudio()
            controller.close()
        }
        try await waitFor { view.playback.player.rate == 1 }
        func key(_ code: UInt16) throws {
            let event = try XCTUnwrap(
                NSEvent.keyEvent(
                    with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                    windowNumber: window.windowNumber, context: nil, characters: "",
                    charactersIgnoringModifiers: "", isARepeat: false, keyCode: code))
            XCTAssertTrue(view.handle(event))
        }
        let enter = expectation(forNotification: NSWindow.didEnterFullScreenNotification, object: window)
        try key(3)
        await fulfillment(of: [enter], timeout: 8)
        XCTAssertTrue(window.styleMask.contains(.fullScreen))
        XCTAssertTrue(view.bounds.contains(view.list.frame))
        let leave = expectation(forNotification: NSWindow.didExitFullScreenNotification, object: window)
        try key(53)
        await fulfillment(of: [leave], timeout: 8)
        XCTAssertTrue(window.isVisible)
        XCTAssertFalse(window.styleMask.contains(.fullScreen))
    }

    func testStillOverviewUsesWholeTrack() async throws {
        let root = try fixtures()
        let input = root.appendingPathComponent("Impulse.wav")
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 16000, channels: 1))
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 16000))
        buffer.frameLength = 16000
        let samples = try XCTUnwrap(buffer.floatChannelData?[0])
        memset(samples, 0, 16000 * 4)
        do {
            let file = try AVAudioFile(forWriting: input, settings: format.settings)
            for i in 0..<18 {
                samples[50] = i == 1 || i == 13 ? 0.75 : 0
                try file.write(from: buffer)
            }
        }
        let levels = await AudioSignal.overview(input)
        XCTAssertEqual(levels.count, 90)
        XCTAssertEqual(levels.indices.filter { levels[$0] > 0 }, [5, 65])
        let repeated = await AudioSignal.overview(input)
        XCTAssertEqual(levels, repeated)

        // Double the duration so each bin is larger than the sampling buffer.
        let long = root.appendingPathComponent("Long.wav")
        do {
            let file = try AVAudioFile(forWriting: long, settings: format.settings)
            samples[50] = 0
            samples[3200] = 0.8
            samples[12800] = 0.7
            for _ in 0..<36 { try file.write(from: buffer) }
        }
        let overview = await AudioSignal.overview(long)
        XCTAssertEqual(overview.count, 90)
        XCTAssertGreaterThan(try XCTUnwrap(overview.first), 0)
        XCTAssertGreaterThan(try XCTUnwrap(overview.last), 0)
    }

    func testFavouriteButtonsHoverAndQueueMembership() async throws {
        let root = try fixtures()
        let view = AudioView(frame: NSRect(x: 0, y: 0, width: 1120, height: 670))
        let window = NSWindow(
            contentRect: view.frame, styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.contentView = view
        defer {
            view.close()
            window.orderOut(nil)
        }
        view.open(root)
        try await waitFor { view.list.rows.count == 3 && view.playback.visualReady }
        view.layoutSubtreeIfNeeded()
        let initial = try XCTUnwrap(view.playback.player.currentItem)
        let table = view.list.table
        func heart(_ row: Int) throws -> AudioButton {
            let cell = try XCTUnwrap(table.view(atColumn: 0, row: row, makeIfNecessary: true))
            return try XCTUnwrap(
                cell.subviews.compactMap { $0 as? AudioButton }.first {
                    $0.toolTip?.contains("Favourites") == true
                })
        }
        let other = try heart(1)
        let event = try XCTUnwrap(
            NSEvent.enterExitEvent(
                with: .mouseEntered, location: .zero, modifierFlags: [], timestamp: 0,
                windowNumber: window.windowNumber, context: nil, eventNumber: 1, trackingNumber: 0,
                userData: nil))
        other.mouseEntered(with: event)
        XCTAssertTrue(other.hovering)
        XCTAssertGreaterThan(other.layer?.backgroundColor?.alpha ?? 0, 0.1)
        other.mouseExited(with: event)
        XCTAssertFalse(other.hovering)
        other.performClick(nil)
        XCTAssertEqual(other.state, .on)
        XCTAssertEqual(view.favourite.state, .off)
        XCTAssertEqual(view.playback.queue?.current, 0)
        view.favourite.performClick(nil)
        XCTAssertEqual(try heart(0).state, .on)
        XCTAssertEqual(view.favourite.state, .on)
        XCTAssertEqual(view.playback.queue?.favourites, [1, 0])
        try heart(0).performClick(nil)
        XCTAssertEqual(view.favourite.state, .off)
        XCTAssertTrue(view.playback.player.currentItem === initial)
        view.playback.step(1)
        XCTAssertEqual(view.favourite.state, .on)
        view.playback.edit { $0.toggleFavourites() }
        view.favourite.performClick(nil)
        XCTAssertEqual(view.list.rows, [])
        XCTAssertNil(view.playback.player.currentItem)
        view.playback.edit { $0.undo() }
        XCTAssertEqual(view.favourite.state, .on)
        view.playback.edit { $0.toggleFavourites() }
        XCTAssertEqual(view.list.rows.count, 3)
    }

    func testVisibleNeighboursStayInPlaceAndRapidSwitchKeepsLastTrack() async throws {
        let root = try fixtures()
        let source = root.appendingPathComponent("long.m3u8")
        let long = "A long playlist title that uses the smaller headline size.wav"
        try FileManager.default.copyItem(
            at: root.appendingPathComponent("Track 1.wav"), to: root.appendingPathComponent(long))
        try Array(repeating: ["Track 2.wav", long], count: 25).flatMap { $0 }.joined(separator: "\n").write(
            to: source, atomically: true, encoding: .utf8)
        let view = AudioView(frame: NSRect(x: 0, y: 0, width: 1120, height: 670))
        let window = NSWindow(
            contentRect: view.frame, styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.contentView = view
        defer {
            view.close()
            window.orderOut(nil)
        }
        view.applyStyle(.minimal, persist: false)
        view.open(source)
        try await waitFor { view.playback.visualReady && view.list.rows.count == 50 }
        view.layoutSubtreeIfNeeded()
        let frame = view.bars.frame
        let p = view.playback
        p.select(22)
        try await waitFor { p.visualReady }
        let before = view.list.table.visibleRect.minY
        XCTAssertGreaterThan(before, 0)
        for i in 0..<11 { p.select(23 + i % 2) }
        XCTAssertFalse(view.bars.values.isEmpty)
        try await waitFor { p.visualReady }
        view.layoutSubtreeIfNeeded()
        XCTAssertEqual(p.queue?.current, 23)
        XCTAssertEqual(p.queue?.url?.lastPathComponent, long)
        XCTAssertEqual(view.bars.frame, frame)
        XCTAssertEqual(view.list.table.visibleRect.minY, before, accuracy: 1)
        p.toggle()
        let shape = view.bars.values
        XCTAssertEqual(shape.count, 90)
        p.seek(0.5)
        try await Task.sleep(for: .milliseconds(180))
        XCTAssertEqual(view.bars.values, shape)
        p.toggle()
        try await Task.sleep(for: .milliseconds(180))
        XCTAssertEqual(view.bars.values, shape)
    }
}

extension AudioTests {
    func testLibraryPersistsAcrossPlayersAndSourceChanges() async throws {
        let root = try fixtures()
        let other = try fixtures()
        let path = root.appendingPathComponent("test.sqlite").path
        let track = root.appendingPathComponent("Track 2.wav")
        let renamed = root.appendingPathComponent("New name.wav")
        do {
            let p = AudioPlayback(library: AudioLibrary(path: path))
            defer { p.close() }
            p.player.isMuted = true
            p.open(track)
            try await waitFor { !p.loading && p.duration > 0 && p.player.rate > 0 }
            p.toggle()
            p.setRate(1.75)
            p.setVolume(0.27)
            p.library.set("sidebarHidden", "1")
            p.edit {
                $0.toggleFavourite(1)
                $0.dismiss(0)
            }
            p.seek(1.75)
            XCTAssertFalse(p.library.failed)
        }
        try FileManager.default.moveItem(at: track, to: renamed)
        let p = AudioPlayback(library: AudioLibrary(path: path))
        defer { p.close() }
        p.player.isMuted = true
        XCTAssertEqual(p.rate, 1.75)
        XCTAssertEqual(p.player.volume, 0.27, accuracy: 0.01)
        XCTAssertEqual(p.library.setting("sidebarHidden"), "1")
        XCTAssertEqual(p.library.history().first?.lastPathComponent, root.lastPathComponent)
        p.open(root)
        try await waitFor { !p.loading && p.player.currentTime().seconds > 0.1 }
        XCTAssertEqual(p.queue?.url?.lastPathComponent, renamed.lastPathComponent)
        XCTAssertGreaterThan(p.player.currentTime().seconds, 1.6)
        XCTAssertEqual(p.queue?.visible.count, 2)
        XCTAssertEqual(p.queue?.favourites.count, 1)
        p.open(other)
        try await waitFor { !p.loading }
        XCTAssertEqual(p.queue?.visible.count, 3)
        p.edit { $0.toggleFavourites() }
        XCTAssertEqual(p.queue?.url?.lastPathComponent, renamed.lastPathComponent)
        p.edit { $0.toggleFavourite($0.current!) }
        p.open(root.appendingPathComponent("Track 10.wav"))
        try await waitFor { !p.loading }
        XCTAssertTrue(p.queue?.favourites.isEmpty == true)
        XCTAssertEqual(p.queue?.url?.lastPathComponent, "Track 10.wav")
    }

    func testPlaylistEditsKeepDuplicatesAndOriginalBytes() async throws {
        let root = try fixtures()
        let path = root.appendingPathComponent("library.sqlite").path
        let playlist = root.appendingPathComponent("local.m3u8")
        let contents = Data("Track 1.wav\nTrack 1.wav\nTrack 2.wav\n".utf8)
        try contents.write(to: playlist)
        for pass in 0..<3 {
            let p = AudioPlayback(library: AudioLibrary(path: path))
            defer { p.close() }
            p.player.isMuted = true
            p.open(playlist)
            try await waitFor { !p.loading }
            switch pass {
            case 0:
                p.edit {
                    $0.toggleFavourite(1)
                    $0.dismiss(0)
                }
                XCTAssertEqual(p.queue?.current, 1)
            case 1:
                XCTAssertEqual(p.queue?.visible, [1, 2])
                XCTAssertEqual(p.queue?.current, 1)
                XCTAssertTrue(p.queue?.isFavourite(1) == true)
                p.edit { $0.restore(0) }
            default:
                XCTAssertEqual(p.queue?.visible, [0, 1, 2])
                XCTAssertTrue(p.queue?.isFavourite(0) == true)
            }
        }
        XCTAssertEqual(try Data(contentsOf: playlist), contents)
    }

    func testReopenViewAndResetAtNaturalEnd() async throws {
        let root = try fixtures()
        let path = root.appendingPathComponent("audio.sqlite").path
        let track = root.appendingPathComponent("Track 10.wav")
        let frame = NSRect(x: 0, y: 0, width: 1120, height: 670)
        do {
            let view = AudioView(frame: frame, library: AudioLibrary(path: path))
            defer { view.close() }
            view.playback.player.isMuted = true
            view.open(track)
            XCTAssertFalse(view.list.isHidden)
            view.setMotion(.ambient)
            let panel = try XCTUnwrap(
                view.subviews.compactMap { $0 as? AudioButton }.first { $0.toolTip == "Toggle list" })
            panel.performClick(nil)
            XCTAssertTrue(view.list.isHidden)
            try await waitFor { !view.playback.loading && view.playback.duration > 0 }
            view.playback.seek(3.65)
            try await waitFor { !view.playback.playing }
        }
        let view = AudioView(frame: frame, library: AudioLibrary(path: path))
        defer { view.close() }
        view.playback.player.isMuted = true
        view.open(root)
        XCTAssertTrue(view.list.isHidden)
        XCTAssertEqual(view.motion, .ambient)
        XCTAssertEqual(view.playback.library.position(AudioLibrary.identity(track)), 0)
        try await waitFor { !view.playback.loading }
        XCTAssertEqual(view.playback.queue?.url?.lastPathComponent, track.lastPathComponent)
    }

    func testUnavailableLibraryKeepsPlaybackWorking() async throws {
        let root = try fixtures()
        let p = AudioPlayback(library: AudioLibrary(path: root.path))
        defer { p.close() }
        XCTAssertTrue(p.library.failed)
        p.player.isMuted = true
        p.open(root)
        try await waitFor { !p.loading && p.player.currentTime().seconds > 0 }
        p.edit { $0.toggleFavourite(1) }
        XCTAssertEqual(p.queue?.favourites, [1])
    }

    func testMoviePreferencesPersistIndependently() throws {
        let name = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let prefs = Preferences(defaults: defaults)
        prefs.videoVolume = 0
        prefs.videoRate = 1.25
        prefs.videoMuted = true
        let restored = Preferences(defaults: defaults)
        XCTAssertEqual(restored.videoVolume, 0)
        XCTAssertTrue(restored.videoMuted)
        XCTAssertEqual(restored.videoRate, 1.25)
    }
}

extension AudioTests {
    func testRealSpectrumFollowsSeekAndStops() async throws {
        let root = try fixtures()
        let input = root.appendingPathComponent("Signal.wav")
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1))
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 44100))
        buffer.frameLength = 44100
        do {
            let file = try AVAudioFile(forWriting: input, settings: format.settings)
            let data = try XCTUnwrap(buffer.floatChannelData?[0])
            for hz in [160.0, 4800.0] {
                for i in 0..<44100 { data[i] = Float(0.5 * sin(2 * Double.pi * hz * Double(i) / 44100)) }
                for _ in 0..<4 { try file.write(from: buffer) }
            }
        }
        let p = AudioPlayback(library: AudioLibrary(path: ":memory:"))
        defer { p.close() }
        p.player.isMuted = true
        p.configureVisual(motion: .live, landscape: false)
        p.open(input)
        func peak() -> Int {
            let bars = p.spectrum?.bands(at: p.player.currentTime().seconds) ?? []
            guard let val = bars.max(), val > 0.3 else { return -1 }
            return bars.firstIndex(of: val) ?? -1
        }
        try await waitFor { (6...15).contains(peak()) }
        XCTAssertEqual(p.levels.count, 0)
        p.seek(5)
        try await waitFor { (34...42).contains(peak()) }
        p.toggle()
        p.configureVisual(motion: .still, landscape: true)
        XCTAssertNil(p.spectrum)
        XCTAssertTrue(p.levels.isEmpty)
        p.configureVisual(motion: .still, landscape: false)
        try await waitFor { p.levels.count == 90 }
    }

    func testTrainAndWindFollowActiveClock() throws {
        let canvas = AudioCanvas(frame: NSRect(x: 0, y: 0, width: 825, height: 530))
        canvas.style = .grove
        canvas.clock = GroveClock(firstTrain: 300)
        canvas.advance(seconds: 50, bass: 1)
        XCTAssertEqual(canvas.clock.elapsed, 0)
        canvas.animated = true
        func render() throws -> Data {
            let rep = try XCTUnwrap(canvas.bitmapImageRepForCachingDisplay(in: canvas.bounds))
            canvas.cacheDisplay(in: canvas.bounds, to: rep)
            return try XCTUnwrap(rep.representation(using: .png, properties: [:]))
        }
        let a = try render()
        canvas.advance(seconds: 1, bass: 0.6)
        XCTAssertNotEqual(a, try render())
        canvas.advance(seconds: 298, bass: 0.4)
        XCTAssertNil(canvas.clock.train)
        canvas.advance(seconds: 12, bass: 0.2)
        XCTAssertEqual(canvas.clock.train, 0.5)
        let train = try render()
        canvas.clock = GroveClock(firstTrain: 550)
        canvas.advance(seconds: 311, bass: 0.2)
        XCTAssertNotEqual(train, try render())
        for _ in 0..<20 {
            let before = canvas.clock.nextTrain
            canvas.advance(seconds: before - canvas.clock.elapsed + 23, bass: 0)
            XCTAssertTrue((300...600).contains(canvas.clock.nextTrain - before))
        }
    }
}
